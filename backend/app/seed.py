"""Explicit development-only category seed for one existing test profile."""

import os
from uuid import UUID, uuid4

from sqlalchemy.dialects.postgresql import insert

from .db import Session
from .models import categories


def seed(uid: UUID) -> None:
    if os.environ.get("ENVIRONMENT") != "development":
        raise RuntimeError("Seeding is restricted to development")
    with Session.begin() as session:
        for name, kind in [("Groceries", "expense"), ("Salary", "income")]:
            session.execute(
                insert(categories)
                .values(
                    user_id=uid,
                    id=uuid4(),
                    name=name,
                    transaction_type=kind,
                    sort_order=0,
                    color=0xFF4F46E5,
                    icon="other",
                    is_archived=False,
                )
                .on_conflict_do_nothing()
            )


if __name__ == "__main__":
    seed(UUID(input("Development user UUID: ")))
