import secrets
from concurrent.futures import ThreadPoolExecutor
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from app.auth import attempts
from app.main import app


@pytest.fixture
def client():
    attempts.clear()
    with TestClient(app, base_url="http://test/api/v1/") as c:
        yield c


def register(c):
    credentials = {"email": f"{uuid4()}@example.com", "password": secrets.token_hex(18)}
    res = c.post("auth/register", json={**credentials, "display_name": "Tester"})
    assert res.status_code == 201, res.text
    pair = res.json()
    return {"Authorization": "Bearer " + pair["access_token"]}, credentials, pair


def create(c, h, path, **data):
    res = c.post(path, headers=h, json=data)
    assert res.status_code == 201, res.text
    return res.json()["id"]


def test_production_transport(client, monkeypatch):
    monkeypatch.setenv("ENVIRONMENT", "production")
    insecure = client.get("health")
    assert insecure.status_code == 400
    assert insecure.headers["cache-control"] == "no-store"
    secure = client.get("https://test/api/v1/health")
    assert secure.status_code == 200
    assert secure.headers["strict-transport-security"] == "max-age=31536000"
    assert secure.headers["x-content-type-options"] == "nosniff"
    assert secure.headers["cache-control"] == "no-store"


def test_sync(client):
    c = client
    h, *_ = register(c)
    other, *_ = register(c)

    def push(*ops):
        return c.post("sync/push", headers=h, json={"operations": ops}).json()[
            "results"
        ]

    def op(kind, data):
        return {
            "operation_id": str(uuid4()),
            "entity_type": kind,
            "entity_id": str(uuid4()),
            "base_version": 0,
            "data": data,
        }

    a = op("accounts", {"name": "Bank", "currency": "INR", "account_type": "bank"})
    cat = create(c, h, "categories", name="Travel", transaction_type="expense")
    tx = op(
        "transactions",
        {
            "currency": "INR",
            "amount_minor": 111,
            "account_id": a["entity_id"],
            "category_id": cat,
            "transaction_type": "expense",
            "transaction_date": "2026-01-01T00:00:00Z",
        },
    )
    res = push(a, op("transactions", {}), tx)
    assert [r["status"] for r in res] == ["applied", "rejected", "applied"]
    assert push(a, tx) == [res[0], res[2]]
    assert push({**a, "data": {}})[0]["status"] == "rejected"
    assert not c.get("sync/pull", headers=other).json()["changes"]
    page = c.get("sync/pull?limit=1", headers=h).json()
    assert page["has_more"] and page["changes"][0]["entity_id"] == cat
    assert (
        len(
            c.get(
                "sync/pull", params={"cursor": page["next_cursor"]}, headers=h
            ).json()["changes"]
        )
        == 2
    )

    def change(action, version):
        return push(
            {
                **tx,
                "operation": action,
                "operation_id": str(uuid4()),
                "base_version": version,
            }
        )[0]

    assert change("delete", 1)["version"] == 2
    conflict = change("upsert", 1)
    assert (
        conflict["status"] == "conflict" and conflict["remote"]["operation"] == "delete"
    )
    assert change("upsert", 2)["version"] == 3
    with ThreadPoolExecutor(2) as pool:
        results = list(pool.map(lambda _: change("upsert", 3), range(2)))
    assert sorted(r["status"] for r in results) == ["applied", "conflict"]


def test_auth(client):
    c = client
    assert c.get("health").status_code == c.get("ready").status_code == 200
    assert c.get("accounts").status_code == 401
    h, credentials, tokens = register(c)
    assert "password_hash" not in c.get("users/me", headers=h).json()
    assert c.post("auth/login", json=credentials).status_code == 200
    body = {"refresh_token": tokens["refresh_token"]}
    rotated = c.post("auth/refresh", json=body)
    assert rotated.status_code == 200
    assert c.post("auth/refresh", json=body).status_code == 401
    assert c.get("users/me", headers=h).status_code == 401
    assert (
        c.post(
            "auth/logout", json={"refresh_token": rotated.json()["refresh_token"]}
        ).status_code
        == 204
    )


def test_ledger(client):
    c = client
    h, *_ = register(c)
    other, *_ = register(c)

    def add(path, **kw):
        return create(c, h, path, **kw)

    a = add(
        "accounts",
        name="Cash",
        account_type="cash",
        currency="INR",
        opening_balance_minor=10000,
    )
    card = add(
        "accounts",
        name="Card",
        account_type="creditCard",
        currency="INR",
        opening_balance_minor=-2000,
    )
    food = add("categories", name="Food", transaction_type="expense")
    pay = add("categories", name="Salary", transaction_type="income")
    data = {
        "currency": "INR",
        "amount_minor": 1000,
        "account_id": a,
        "category_id": food,
        "transaction_type": "expense",
        "transaction_date": "2024-02-29T14:30:00Z",
    }
    assert c.post("transactions", headers=other, json=data).status_code == 404
    for field, value in [
        ("amount_minor", 1.25),
        ("amount_minor", 0),
        ("amount_minor", 2**63),
        ("currency", "USD"),
        ("category_id", pay),
        ("user_id", str(uuid4())),
    ]:
        assert (
            c.post("transactions", headers=h, json={**data, field: value}).status_code
            == 422
        )
    period = "?currency=INR&start=2024-02-01&end=2024-03-01"

    def overview():
        return c.get("analytics/overview" + period, headers=h).json()["data"]

    add(
        "transactions",
        **{
            **data,
            "category_id": None,
            "destination_account_id": card,
            "amount_minor": 2000,
            "transaction_type": "transfer",
        },
    )
    assert overview()["savings_rate"] is None
    add(
        "transactions",
        **{
            **data,
            "category_id": pay,
            "amount_minor": 4000,
            "transaction_type": "income",
        },
    )
    retry = {**h, "Idempotency-Key": str(uuid4())}
    first = c.post("transactions", headers=retry, json=data)
    assert first.status_code == 201, first.text
    assert first.json() == c.post("transactions", headers=retry, json=data).json()
    assert (
        c.post(
            "transactions", headers=retry, json={**data, "amount_minor": 3}
        ).status_code
        == 409
    )
    path = "transactions/" + first.json()["id"]
    assert c.get(path, headers=other).status_code == 404
    assert c.get("transactions", headers=other).json()["items"] == []
    assert overview()["savings_rate"] == 75
    filtered = c.get(
        "transactions",
        params={"search": "food", "min_minor": 1000, "max_minor": 1000},
        headers=h,
    )
    assert [r["id"] for r in filtered.json()["items"]] == [first.json()["id"]]
    assert c.get("transactions?tag=missing", headers=h).json()["items"] == []
    assert (
        c.get("analytics/trends" + period, headers=h).json()["data"][-1][
            "balance_minor"
        ]
        == 11000
    )
    assert (
        c.get("analytics/category-breakdown" + period, headers=h).json()["data"][0][
            "share_tenths"
        ]
        == 1000
    )
    assert sorted(
        r["balance_minor"] for r in c.get("accounts", headers=h).json()["items"]
    ) == [0, 11000]
    page = c.get("transactions?limit=2", headers=h).json()
    assert (
        len(
            c.get(
                "transactions", headers=h, params={"cursor": page["next_cursor"]}
            ).json()["items"]
        )
        == 1
    )
    add(
        "budgets",
        amount_minor=1250,
        currency="INR",
        period_start="2024-02-01",
        period_end="2024-03-01",
        category_id=food,
    )
    assert c.get("budgets", headers=h).json()["items"][0]["status"] == "warning"

    def edit(n):
        return c.patch(
            path, headers=h, json={"version": 1, "amount_minor": n}
        ).status_code

    with ThreadPoolExecutor(2) as pool:
        assert sorted(pool.map(edit, [401, 501])) == [200, 409]
    assert c.delete(path + "?version=2", headers=h).status_code == 204
    assert overview()["expense_minor"] == 0
    rule = add(
        "recurring",
        frequency="monthly",
        start_date="2024-02-01",
        next_due_date="2024-02-01",
        **{k: v for k, v in data.items() if k != "transaction_date"},
    )
    entry = {**data, "recurring_rule_id": rule, "occurrence_date": "2024-02-01"}
    add("transactions", **entry)
    assert c.post("transactions", headers=h, json=entry).status_code == 409
    assert c.delete(f"categories/{food}?version=1", headers=h).status_code == 204
    assert c.post("transactions", headers=h, json=data).status_code == 422
    assert c.delete("users/me", headers=h).status_code == 204
    assert c.get("users/me", headers=h).status_code == 401


def test_limit(client):
    for _ in range(30):
        client.post("auth/refresh", json={})
    assert client.post("auth/refresh", json={}).status_code == 429


def test_private_errors_profile_and_currency(client):
    c = client
    h, credentials, _ = register(c)
    denied = c.post(
        "auth/login", json={**credentials, "password": secrets.token_hex(20)}
    )
    assert denied.status_code == 401
    assert credentials["email"] not in denied.text
    assert (
        c.patch("users/me", headers=h, json={"timezone": "invalid/zone"}).status_code
        == 422
    )
    profile = c.patch(
        "users/me",
        headers=h,
        json={"timezone": "America/New_York", "default_currency": "USD"},
    )
    assert profile.json()["default_currency"] == "USD"
    assert "password_hash" not in profile.json()
    assert (
        c.post(
            "auth/register", json={**credentials, "display_name": "Test"}
        ).status_code
        == 409
    )
    assert (
        c.get("transactions", headers=h, params={"cursor": "invalid"}).status_code
        == 422
    )
    assert c.delete("users/me", headers=h).status_code == 204


def test_transfers_reject_mismatches_and_retries_are_atomic(client):
    h, *_ = register(client)

    def account(name, currency):
        return create(
            client, h, "accounts", name=name, account_type="bank", currency=currency
        )

    a = account("Main", "INR")
    b = account("Card", "USD")
    data = {
        "amount_minor": 10,
        "currency": "INR",
        "account_id": a,
        "transaction_type": "transfer",
        "transaction_date": "2024-03-10T05:00:00Z",
    }
    for destination in (a, b, None):
        assert (
            client.post(
                "transactions",
                headers=h,
                json={**data, "destination_account_id": destination},
            ).status_code
            == 422
        )
    data["destination_account_id"] = account("Savings", "INR")
    headers = {**h, "Idempotency-Key": str(uuid4())}

    def submit(_):
        return client.post("transactions", headers=headers, json=data)

    with ThreadPoolExecutor(2) as pool:
        first, second = pool.map(submit, range(2))
    assert first.status_code == second.status_code == 201
    assert first.json() == second.json()
    assert len(client.get("transactions", headers=h).json()["items"]) == 1
    assert client.delete("users/me", headers=h).status_code == 204
