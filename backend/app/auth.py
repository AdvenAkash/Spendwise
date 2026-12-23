import hashlib
import os
import secrets
import time
from collections import deque
from datetime import UTC, datetime, timedelta
from threading import Lock
from typing import Annotated
from uuid import UUID, uuid4

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import delete, insert, select, update
from sqlalchemy.orm import Session

from .db import database
from .models import sessions, users
from .schemas import Login, Profile, Refresh, Register

DB = Annotated[Session, Depends(database, scope="function")]
router = APIRouter()
key = os.environ["JWT_SECRET"]
if len(key.encode()) < 32:
    raise RuntimeError("JWT_SECRET requires at least 32 bytes")
hasher = PasswordHasher()
dummy = hasher.hash(secrets.token_hex())
attempts: dict[str, deque[float]] = {}
lock = Lock()


def throttle(request: Request):
    host = request.client.host if request.client else "unknown"
    now = time.monotonic()
    with lock:
        if len(attempts) > 1000:
            for k in list(attempts):
                if attempts[k][-1] < now - 60:
                    del attempts[k]
        bucket = attempts.setdefault(host, deque())
        while bucket and bucket[0] < now - 60:
            bucket.popleft()
        if len(bucket) >= 30:
            raise HTTPException(429, "Too many authentication attempts")
        bucket.append(now)


def digest(token):
    return hashlib.sha256(token.encode()).hexdigest()


def denied():
    return HTTPException(401, "Invalid or expired credentials")


def issue(db, user_id):
    now = datetime.now(UTC)
    sid = uuid4()

    def sign(kind, minutes):
        return jwt.encode(
            {
                "sub": str(user_id),
                "sid": str(sid),
                "kind": kind,
                "iat": now,
                "exp": now + timedelta(minutes=minutes),
                "iss": "spendwise",
            },
            key,
            algorithm="HS256",
        )

    refresh = sign("refresh", 43200)
    db.execute(
        insert(sessions).values(
            id=sid,
            user_id=user_id,
            token_hash=digest(refresh),
            created_at=now,
            expires_at=now + timedelta(days=30),
        )
    )
    return {
        "access_token": sign("access", 15),
        "refresh_token": refresh,
        "token_type": "bearer",
        "expires_in": 900,
    }


def claims(token, kind):
    try:
        payload = jwt.decode(
            token,
            key,
            algorithms=["HS256"],
            issuer="spendwise",
            options={"require": ["exp", "iat", "sub", "sid", "kind"]},
        )
        if payload["kind"] != kind:
            raise denied()
        return UUID(payload["sub"]), UUID(payload["sid"])
    except (jwt.InvalidTokenError, ValueError, TypeError):
        raise denied() from None


def principal(
    db: DB,
    credentials: Annotated[
        HTTPAuthorizationCredentials | None, Depends(HTTPBearer(auto_error=False))
    ],
):
    if not credentials:
        raise denied()
    uid, sid = claims(credentials.credentials, "access")
    user = (
        db.execute(
            select(users)
            .join(sessions, users.c.id == sessions.c.user_id)
            .where(
                users.c.id == uid,
                sessions.c.id == sid,
                sessions.c.revoked_at.is_(None),
                sessions.c.expires_at > datetime.now(UTC),
            )
        )
        .mappings()
        .first()
    )
    if not user:
        raise denied()
    return dict(user)


User = Annotated[dict, Depends(principal)]


def public(user):
    return {k: v for k, v in user.items() if k != "password_hash"}


@router.post("/auth/register", status_code=201, dependencies=[Depends(throttle)])
def register(body: Register, db: DB):
    uid = uuid4()
    db.execute(
        insert(users).values(
            **body.model_dump(exclude={"email", "password"}),
            id=uid,
            email=body.email.lower(),
            password_hash=hasher.hash(body.password.get_secret_value()),
        )
    )
    return issue(db, uid)


@router.post("/auth/login", dependencies=[Depends(throttle)])
def login(body: Login, db: DB):
    row = (
        db.execute(select(users).where(users.c.email == body.email.lower()))
        .mappings()
        .first()
    )
    try:
        hasher.verify(
            row["password_hash"] if row else dummy, body.password.get_secret_value()
        )
    except VerifyMismatchError:
        raise denied() from None
    if not row:
        raise denied()
    return issue(db, row["id"])


def revoke(db, body):
    token = body.refresh_token.get_secret_value()
    uid, sid = claims(token, "refresh")
    now = datetime.now(UTC)
    changed = db.scalar(
        update(sessions)
        .where(
            sessions.c.user_id == uid,
            sessions.c.id == sid,
            sessions.c.revoked_at.is_(None),
            sessions.c.expires_at > now,
            sessions.c.token_hash == digest(token),
        )
        .values(revoked_at=now)
        .returning(sessions.c.id)
    )
    if not changed:
        raise denied()
    return uid


@router.post("/auth/refresh", dependencies=[Depends(throttle)])
def rotate(body: Refresh, db: DB):
    return issue(db, revoke(db, body))


@router.post("/auth/logout", status_code=204, dependencies=[Depends(throttle)])
def logout(body: Refresh, db: DB):
    revoke(db, body)


@router.get("/users/me")
def me(user: User):
    return public(user)


@router.patch("/users/me")
def edit(body: dict, db: DB, user: User):
    profile = Profile.model_validate(
        {**{k: user[k] for k in Profile.model_fields}, **body}
    )
    return public(
        db.execute(
            update(users)
            .where(users.c.id == user["id"])
            .values(**profile.model_dump(), updated_at=datetime.now(UTC))
            .returning(users)
        )
        .mappings()
        .one()
    )


@router.delete("/users/me", status_code=204)
def remove(db: DB, user: User):
    db.execute(delete(users).where(users.c.id == user["id"]))
