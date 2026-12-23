"""Owner-scoped financial commands and queries."""

import hashlib
import json
from datetime import UTC, datetime, time
from uuid import UUID, uuid4
from zoneinfo import ZoneInfo

from fastapi import HTTPException
from fastapi.encoders import jsonable_encoder
from sqlalchemy import Insert, Update, delete, func, insert, or_, select, update

from .models import (
    accounts,
    budgets,
    categories,
    receipts,
    rules,
    users,
)
from .models import transactions as tx


def require(condition, message="Invalid financial reference", status=422):
    if not condition:
        raise HTTPException(status, message)


def scoped(table, uid):
    query = select(table).where(table.c.user_id == uid)
    return query.where(tx.c.deleted_at.is_(None)) if table is tx else query


def get(db, table, uid, id):
    row = db.execute(scoped(table, uid).where(table.c.id == id)).mappings().first()
    require(row, "Record not found", 404)
    return dict(row)


def validate(db, uid, data, old, bootstrap=False):
    for field in (
        "account_id",
        "destination_account_id",
        "category_id",
        "recurring_rule_id",
    ):
        if not data.get(field):
            continue
        table = {"category_id": categories, "recurring_rule_id": rules}.get(
            field, accounts
        )
        ref = get(db, table, uid, data[field])
        require(
            bootstrap or not ref.get("is_archived") or old.get(field) == data[field],
            "Archived reference",
        )
        if table is categories:
            require(ref["transaction_type"] == data.get("transaction_type", "expense"))
        else:
            require(ref["currency"] == data["currency"])
        if table is rules and not bootstrap:
            require(
                all(
                    ref[k] == data[k]
                    for k in ("account_id", "category_id", "transaction_type")
                )
            )
            due = data["occurrence_date"]
            require(
                due >= ref["start_date"]
                and (not ref["end_date"] or due <= ref["end_date"])
            )


def command(db, user, table, schema, method, id, body, key, bootstrap=False):
    uid = user["id"]
    # Serialize writes per owner, including concurrent retries and reference changes.
    require(
        db.scalar(select(users.c.id).where(users.c.id == uid).with_for_update()),
        "User unavailable",
        401,
    )
    op = f"{method}:{table.name}:{id}"
    digest = hashlib.sha256(
        json.dumps(jsonable_encoder(body), sort_keys=True).encode()
    ).hexdigest()
    if key:
        receipt = (
            db.execute(
                select(receipts).where(
                    receipts.c.user_id == uid,
                    receipts.c.operation == op,
                    receipts.c.key == key,
                )
            )
            .mappings()
            .first()
        )
        if receipt:
            require(receipt["digest"] == digest, "Idempotency key reused", 409)
            return receipt["response"]
    now = datetime.now(UTC)
    old = get(db, table, uid, id) if id else {}
    if old:
        version = body.pop("version", None)
        require(
            type(version) is int and version == old["version"], "Version conflict", 409
        )
        target = (
            (table.c.user_id == uid) & (table.c.id == id) & (table.c.version == version)
        )
    if method == "DELETE":
        if (
            table is budgets
            or table is rules
            and not db.scalar(
                select(tx.c.id)
                .where(tx.c.user_id == uid, tx.c.recurring_rule_id == id)
                .limit(1)
            )
        ):
            db.execute(delete(table).where(target))
        else:
            changes = (
                {"deleted_at": now}
                if table is tx
                else {"is_active": False}
                if table is rules
                else {"is_archived": True}
            )
            db.execute(
                update(table)
                .where(target)
                .values(**changes, updated_at=now, version=old["version"] + 1)
            )
        result = None
    else:
        if old:
            for field in (
                "currency",
                "transaction_type" if table is categories else "id",
                "recurring_rule_id",
                "occurrence_date",
            ):
                require(
                    field not in body or body[field] == old.get(field),
                    "Immutable field",
                )
            data = schema.model_validate(
                {**{k: old[k] for k in schema.model_fields}, **body}
            ).model_dump()
        else:
            data = body
        validate(db, uid, data, old, bootstrap)
        stmt: Update | Insert
        if old:
            stmt = (
                update(table)
                .where(target)
                .values(**data, updated_at=now, version=old["version"] + 1)
            )
        else:
            new_id = data.pop("id", None) or uuid4()
            stmt = insert(table).values(**data, id=new_id, user_id=uid)
        result = jsonable_encoder(
            dict(db.execute(stmt.returning(table)).mappings().one())
        )
    if key:
        db.execute(
            insert(receipts).values(
                user_id=uid, operation=op, key=key, digest=digest, response=result
            )
        )
    return result


def list_records(
    db,
    user,
    table,
    limit,
    cursor,
    sort,
    currency,
    kind,
    account,
    category,
    start,
    end,
    search,
    tag,
    minimum,
    maximum,
):
    uid = user["id"]
    q = scoped(table, uid)
    if table is tx:
        if minimum is not None:
            q = q.where(tx.c.amount_minor >= minimum)
        if maximum is not None:
            q = q.where(tx.c.amount_minor <= maximum)
        if minimum is not None and maximum is not None:
            require(minimum <= maximum, "Invalid amount range")
        if tag:
            from sqlalchemy.dialects.postgresql import JSONB

            q = q.where(tx.c.tags.cast(JSONB).contains([tag]))
        if search:
            matching = select(categories.c.id).where(
                categories.c.user_id == uid,
                categories.c.name.icontains(search, autoescape=True),
            )
            q = q.where(
                or_(
                    tx.c.title.icontains(search, autoescape=True),
                    tx.c.notes.icontains(search, autoescape=True),
                    tx.c.category_id.in_(matching),
                )
            )
    if currency and "currency" in table.c:
        q = q.where(table.c.currency == currency)
    if kind and "transaction_type" in table.c:
        q = q.where(table.c.transaction_type == kind)
    if category and "category_id" in table.c:
        q = q.where(table.c.category_id == category)
    if account and table is rules:
        q = q.where(rules.c.account_id == account)
    if account and table is tx:
        q = q.where(
            or_(tx.c.account_id == account, tx.c.destination_account_id == account)
        )
    stamp = tx.c.transaction_date if table is tx else table.c.created_at
    if start:
        q = q.where(stamp >= start)
    if end:
        q = q.where(stamp < end)
    if start and end:
        require(start < end, "Invalid date range")
    if cursor:
        try:
            raw, identifier = cursor.split("|")
            point = datetime.fromisoformat(raw)
            require(point.tzinfo, "Invalid cursor")
            rid = UUID(identifier)
        except ValueError:
            raise HTTPException(422, "Invalid cursor") from None
        q = q.where(
            or_(stamp < point, (stamp == point) & (table.c.id < rid))
            if sort == "desc"
            else or_(stamp > point, (stamp == point) & (table.c.id > rid))
        )
    order = lambda c: c.desc() if sort == "desc" else c.asc()
    rows = [
        dict(r)
        for r in db.execute(
            q.order_by(order(stamp), order(table.c.id)).limit(limit + 1)
        ).mappings()
    ]
    more = len(rows) > limit
    rows = rows[:limit]
    if table is accounts and rows:
        ids = [r["id"] for r in rows]
        totals = {r["id"]: r["opening_balance_minor"] for r in rows}
        for t in db.execute(
            scoped(tx, uid)
            .with_only_columns(
                tx.c.account_id,
                tx.c.destination_account_id,
                tx.c.transaction_type,
                tx.c.amount_minor,
            )
            .where(or_(tx.c.account_id.in_(ids), tx.c.destination_account_id.in_(ids)))
            .execution_options(yield_per=500)
        ).mappings():
            if t.account_id in totals:
                totals[t.account_id] += (
                    t.amount_minor
                    if t.transaction_type == "income"
                    else -t.amount_minor
                )
            if t.destination_account_id in totals:
                totals[t.destination_account_id] += t.amount_minor
        for r in rows:
            r["balance_minor"] = totals[r["id"]]
    if table is budgets:
        zone = ZoneInfo(user["timezone"])
        for r in rows:
            q = select(func.sum(tx.c.amount_minor)).where(
                tx.c.user_id == uid,
                tx.c.deleted_at.is_(None),
                tx.c.currency == r["currency"],
                tx.c.transaction_type == "expense",
                tx.c.transaction_date
                >= datetime.combine(r["period_start"], time.min, zone),
                tx.c.transaction_date
                < datetime.combine(r["period_end"], time.min, zone),
            )
            if r["category_id"]:
                q = q.where(tx.c.category_id == r["category_id"])
            spent = int(db.scalar(q) or 0)
            percent = spent * 100 // r["amount_minor"]
            r.update(
                spent_minor=spent,
                remaining_minor=r["amount_minor"] - spent,
                percent=percent,
                status="exceeded"
                if percent >= 100
                else "warning"
                if percent >= 80
                else "normal",
            )
    return {
        "items": rows,
        "next_cursor": f"{rows[-1][stamp.name].isoformat()}|{rows[-1]['id']}"
        if more
        else None,
    }
