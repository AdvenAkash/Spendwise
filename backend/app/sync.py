"""Push operations independently with a durable replay receipt for each success."""

import hashlib
import json
from datetime import UTC, datetime
from typing import Literal
from uuid import UUID

from fastapi import APIRouter, HTTPException, Query
from fastapi.encoders import jsonable_encoder
from pydantic import Field, ValidationError
from sqlalchemy import Table, insert, select, update
from sqlalchemy.exc import DataError, IntegrityError

from . import ledger
from . import models as m
from . import schemas as s
from .auth import DB, User

router = APIRouter(prefix="/sync", tags=["sync"])
resources: dict[str, tuple[Table, type[s.Input]]] = {
    "accounts": (m.accounts, s.Account),
    "categories": (m.categories, s.Category),
    "transactions": (m.transactions, s.Transaction),
    "budgets": (m.budgets, s.Budget),
    "recurring_rules": (m.rules, s.Rule),
}


class Operation(s.Input):
    operation_id: UUID
    entity_type: Literal[
        "accounts", "categories", "transactions", "budgets", "recurring_rules"
    ]
    entity_id: UUID
    base_version: int = Field(strict=True, ge=0, lt=2**31)
    operation: Literal["upsert", "delete"] = "upsert"
    data: dict = Field(default_factory=dict)


class Batch(s.Input):
    operations: list[Operation] = Field(min_length=1, max_length=100)


def latest(db, uid, op):
    c = m.changes.c
    return (
        db.execute(
            select(m.changes)
            .where(
                c.user_id == uid,
                c.entity_type == op.entity_type,
                c.entity_id == op.entity_id,
            )
            .order_by(c.change_sequence.desc())
            .limit(1)
        )
        .mappings()
        .first()
    )


def apply(db, user, op):
    uid = user["id"]
    key = str(op.operation_id)
    digest = hashlib.sha256(
        json.dumps(op.model_dump(mode="json"), sort_keys=True).encode()
    ).hexdigest()
    c = m.receipts.c
    prior = (
        db.execute(
            select(m.receipts).where(
                c.user_id == uid, c.operation == "sync", c.key == key
            )
        )
        .mappings()
        .first()
    )
    if prior:
        ledger.require(prior.digest == digest, "Reused operation", 409)
        return prior.response
    row = latest(db, uid, op)
    ledger.require(
        (row.entity_version if row else 0) == op.base_version, "Version conflict", 409
    )
    table, schema = resources[op.entity_type]
    if op.operation == "delete":
        ledger.require(
            table is m.transactions and row is not None and row.operation != "delete",
            "Invalid deletion",
        )
        ledger.command(
            db,
            user,
            table,
            schema,
            "DELETE",
            op.entity_id,
            {"version": op.base_version},
            None,
        )
    else:
        data = schema.model_validate(op.data).model_dump()
        if not row:
            ledger.command(
                db,
                user,
                table,
                schema,
                "POST",
                None,
                {**data, "id": op.entity_id},
                None,
                bootstrap=True,
            )
        elif row.operation == "delete":
            ledger.require(table is m.transactions, "Record removed", 409)
            old = (
                db.execute(
                    select(table).where(
                        table.c.user_id == uid, table.c.id == op.entity_id
                    )
                )
                .mappings()
                .one()
            )
            ledger.require(
                all(
                    old[k] == data[k]
                    for k in ("currency", "recurring_rule_id", "occurrence_date")
                ),
                "Immutable field",
            )
            ledger.validate(db, uid, data, old)
            db.execute(
                update(table)
                .where(table.c.id == op.entity_id, table.c.user_id == uid)
                .values(
                    **data,
                    version=op.base_version + 1,
                    deleted_at=None,
                    updated_at=datetime.now(UTC),
                )
            )
        else:
            ledger.command(
                db,
                user,
                table,
                schema,
                "PATCH",
                op.entity_id,
                {**data, "version": op.base_version},
                None,
            )
    result = {"operation_id": key, "status": "applied", "version": op.base_version + 1}
    db.execute(
        insert(m.receipts).values(
            user_id=uid, operation="sync", key=key, digest=digest, response=result
        )
    )
    return result


@router.post("/push")
def push(batch: Batch, user: User, db: DB):
    uid = user["id"]
    ledger.require(
        db.scalar(select(m.users.c.id).where(m.users.c.id == uid).with_for_update()),
        "User unavailable",
        401,
    )
    results = []
    for op in batch.operations:
        try:
            with db.begin_nested():
                result = apply(db, user, op)
        except (ValidationError, HTTPException, IntegrityError, DataError) as exc:
            row = latest(db, uid, op)
            result = {
                "operation_id": str(op.operation_id),
                "status": "conflict"
                if row
                and row.entity_version != op.base_version
                and isinstance(exc, HTTPException)
                and exc.detail == "Version conflict"
                else "rejected",
                "remote": jsonable_encoder(dict(row)) if row else None,
                "reason": exc.detail
                if isinstance(exc, HTTPException)
                else "Duplicate or invalid record",
            }
        results.append(result)
    return {"results": results}


@router.get("/pull")
def pull(
    user: User,
    db: DB,
    cursor: int = Query(0, ge=0, le=2**63 - 1),
    limit: int = Query(100, ge=1, le=500),
):
    c = m.changes.c
    rows = (
        db.execute(
            select(m.changes)
            .where(c.user_id == user["id"], c.change_sequence > cursor)
            .order_by(c.change_sequence)
            .limit(limit + 1)
        )
        .mappings()
        .all()
    )
    page = [dict(row) for row in rows[:limit]]
    return {
        "changes": page,
        "next_cursor": page[-1]["change_sequence"] if page else cursor,
        "has_more": len(rows) > limit,
    }
