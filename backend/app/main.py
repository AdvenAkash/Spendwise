import os
from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, FastAPI, Header, Query
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic import AwareDatetime, ValidationError, create_model
from sqlalchemy import text
from sqlalchemy.exc import DataError, IntegrityError, SQLAlchemyError
from starlette.exceptions import HTTPException as HTTPError

from . import analytics, auth, ledger, models, schemas, sync
from .auth import DB, User

app = FastAPI(
    title="Spendwise",
    version="1.0.0",
    openapi_url=None if os.getenv("ENVIRONMENT") == "production" else "/openapi.json",
)
api = APIRouter(prefix="/api/v1")
api.include_router(auth.router)
api.include_router(sync.router)
api.include_router(analytics.router)


def error(status, message, fields=None):
    return JSONResponse(
        {"error": {"code": str(status), "message": message, "fields": fields or []}},
        status_code=status,
    )


@app.middleware("http")
async def secure(request, call_next):
    production = os.getenv("ENVIRONMENT") == "production"
    if production and request.url.scheme != "https":
        response = error(400, "HTTPS required")
    else:
        response = await call_next(request)
    if production and request.url.scheme == "https":
        response.headers["Strict-Transport-Security"] = "max-age=31536000"
    response.headers["Cache-Control"] = "no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    return response


@app.exception_handler(HTTPError)
async def http_error(request, exc):
    return error(exc.status_code, exc.detail)


@app.exception_handler(RequestValidationError)
@app.exception_handler(ValidationError)
async def invalid(request, exc):
    return error(422, "Invalid input", [list(e["loc"]) for e in exc.errors()])


@app.exception_handler(IntegrityError)
async def conflict(request, exc):
    return error(409, "Duplicate or conflicting record")


@app.exception_handler(DataError)
async def bad_value(request, exc):
    return error(422, "Invalid value")


@app.exception_handler(SQLAlchemyError)
async def unavailable(request, exc):
    return error(503, "Storage unavailable")


@api.get("/health")
def health():
    return {"status": "ok"}


@api.get("/ready")
def ready(db: DB):
    db.execute(text("SELECT 1 FROM alembic_version")).one()
    return {"status": "ready"}


Key = Annotated[
    str | None, Header(alias="Idempotency-Key", min_length=1, max_length=128)
]


def resource(path, table, schema):
    router = APIRouter(prefix="/" + path, tags=[path])
    create_schema = create_model(
        schema.__name__ + "Create", __base__=schema, id=(UUID | None, None)
    )

    def create(body: schemas.Input, db: DB, user: User, key: Key = None):
        return ledger.command(
            db, user, table, schema, "POST", None, body.model_dump(), key
        )

    # Give each generated endpoint its own validation and OpenAPI model.
    create.__annotations__["body"] = create_schema
    router.post("", status_code=201)(create)

    @router.get("")
    def listing(
        db: DB,
        user: User,
        limit: int = Query(40, ge=1, le=100),
        cursor: str | None = None,
        sort: Literal["asc", "desc"] = "desc",
        currency: schemas.Currency | None = None,
        transaction_type: schemas.Kind | None = None,
        account_id: UUID | None = None,
        category_id: UUID | None = None,
        start: AwareDatetime | None = None,
        end: AwareDatetime | None = None,
        search: str | None = Query(None, max_length=100),
        tag: str | None = Query(None, max_length=32),
        min_minor: int | None = Query(None, ge=0, le=2**63 - 1),
        max_minor: int | None = Query(None, ge=0, le=2**63 - 1),
    ):
        return ledger.list_records(
            db,
            user,
            table,
            limit,
            cursor,
            sort,
            currency,
            transaction_type,
            account_id,
            category_id,
            start,
            end,
            search,
            tag,
            min_minor,
            max_minor,
        )

    @router.get("/{id}")
    def read(id: UUID, db: DB, user: User):
        return ledger.get(db, table, user["id"], id)

    @router.patch("/{id}")
    def patch(id: UUID, body: dict, db: DB, user: User, key: Key = None):
        return ledger.command(db, user, table, schema, "PATCH", id, body, key)

    @router.delete("/{id}", status_code=204)
    def remove(id: UUID, version: int, db: DB, user: User, key: Key = None):
        ledger.command(db, user, table, schema, "DELETE", id, {"version": version}, key)

    api.include_router(router)


for item in [
    ("accounts", models.accounts, schemas.Account),
    ("categories", models.categories, schemas.Category),
    ("transactions", models.transactions, schemas.Transaction),
    ("budgets", models.budgets, schemas.Budget),
    ("recurring", models.rules, schemas.Rule),
]:
    resource(*item)
app.include_router(api)
