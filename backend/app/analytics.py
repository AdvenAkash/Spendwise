from datetime import date, datetime, time, timedelta
from typing import Literal
from zoneinfo import ZoneInfo

from fastapi import APIRouter
from sqlalchemy import func, select

from .auth import DB, User
from .ledger import require, scoped
from .models import accounts
from .models import transactions as tx
from .schemas import Currency

router = APIRouter(prefix="/analytics")


def summarize(db, user, currency, start, end, interval):
    require(0 < (end - start).days <= 3660, "Choose an exclusive end within ten years")
    zone = ZoneInfo(user["timezone"])
    require(1900 <= start.year and end.year <= 2201, "Unsupported reporting dates")
    first = datetime.combine(start, time.min, zone)
    previous_start = datetime.combine(start - (end - start), time.min, zone)
    previous: dict[str, int] = {}
    stop = datetime.combine(end, time.min, zone)
    uid = user["id"]
    balance = int(
        db.scalar(
            select(func.sum(accounts.c.opening_balance_minor)).where(
                accounts.c.user_id == uid, accounts.c.currency == currency
            )
        )
        or 0
    )
    series = {}
    day = start
    while day < end:
        series[day] = {"date": day, "income_minor": 0, "expense_minor": 0}
        if interval == "monthly":
            day = date(day.year + day.month // 12, day.month % 12 + 1, 1)
        else:
            day += timedelta(days=1 if interval == "daily" else 7 - day.weekday())
    groups: dict[str, int] = {}
    income = expense = largest = 0
    q = scoped(tx, uid).where(
        tx.c.currency == currency,
        tx.c.transaction_date < stop,
        tx.c.transaction_type != "transfer",
    )
    for row in db.execute(q.execution_options(yield_per=500)).mappings():
        n = row.amount_minor
        credit = row.transaction_type == "income"
        if row.transaction_date < first:
            balance += n if credit else -n
            if not credit and row.transaction_date >= previous_start:
                previous[row.category_id] = previous.get(row.category_id, 0) + n
            continue
        d = row.transaction_date.astimezone(zone).date()
        if interval == "monthly":
            d = max(start, d.replace(day=1))
        elif interval == "weekly":
            d = max(start, d - timedelta(days=d.weekday()))
        series[d]["income_minor" if credit else "expense_minor"] += n
        if credit:
            income += n
        else:
            expense += n
            largest = max(largest, n)
            groups[row.category_id] = groups.get(row.category_id, 0) + n
    for point in series.values():
        net = point["income_minor"] - point["expense_minor"]
        balance += net
        point.update(net_minor=net, balance_minor=balance)
    net = income - expense
    days = (end - start).days
    return {
        "currency": currency,
        "start": start,
        "end": end,
        "overview": {
            "income_minor": income,
            "expense_minor": expense,
            "net_minor": net,
            "average_daily_minor": (expense + days // 2) // days,
            "largest_expense_minor": largest,
            "top_category_id": max(groups, key=groups.__getitem__) if groups else None,
            "savings_rate": None
            if not income
            else (1 if net >= 0 else -1) * (abs(net) * 100 // income),
        },
        "category-breakdown": [
            {
                "category_id": k,
                "amount_minor": v,
                "share_tenths": (v * 1000 + expense // 2) // expense if expense else 0,
                "previous_minor": previous.get(k, 0),
                "difference_minor": v - previous.get(k, 0),
            }
            for k, v in sorted(
                ({k: 0 for k in previous} | groups).items(),
                key=lambda p: (-p[1], str(p[0])),
            )
        ],
        "series": list(series.values()),
    }


def register_metric(metric):
    def report(
        db: DB,
        user: User,
        currency: Currency,
        start: date,
        end: date,
        interval: Literal["daily", "weekly", "monthly"] = "daily",
    ):
        data = summarize(db, user, currency, start, end, interval)
        return {
            "currency": currency,
            "start": start,
            "end": end,
            "data": data.get(metric, data["series"]),
        }

    router.add_api_route("/" + metric, report, name=metric)


for metric in ("overview", "cash-flow", "category-breakdown", "trends"):
    register_metric(metric)
