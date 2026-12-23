"""Relational integrity is enforced independently of HTTP validation."""

import sqlalchemy as sa

meta = sa.MetaData()
C = sa.Column
S = sa.String
U = sa.Uuid
T = sa.DateTime(timezone=True)


def col(name, kind=S, **kw):
    return C(name, kind, nullable=False, **kw)


def key():
    return col("id", U, primary_key=True)


def owner():
    return C(
        "user_id",
        U,
        sa.ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )


def timestamps():
    return [
        col("created_at", T, server_default=sa.func.now()),
        col("updated_at", T, server_default=sa.func.now()),
    ]


users = sa.Table(
    "users",
    meta,
    key(),
    col("email", unique=True),
    col("password_hash"),
    col("display_name"),
    col("timezone"),
    col("default_currency"),
    *timestamps(),
)
sessions = sa.Table(
    "refresh_sessions",
    meta,
    key(),
    owner(),
    col("token_hash", unique=True),
    col("created_at", T),
    col("expires_at", T),
    C("revoked_at", T),
)
receipts = sa.Table(
    "write_receipts",
    meta,
    owner(),
    col("operation"),
    col("key"),
    col("digest"),
    col("response", sa.JSON),
    sa.PrimaryKeyConstraint("user_id", "operation", "key"),
)


def entity(name, *fields):
    return sa.Table(
        name,
        meta,
        key(),
        owner(),
        *fields,
        col("version", sa.Integer, server_default="1"),
        sa.CheckConstraint("version>0"),
        *timestamps(),
        sa.UniqueConstraint("user_id", "id"),
    )


def display():
    return [
        col("name"),
        col("icon"),
        col("color", sa.BigInteger),
        col("is_archived", sa.Boolean),
    ]


accounts = entity(
    "accounts",
    *display(),
    col("account_type"),
    col("opening_balance_minor", sa.BigInteger),
    col("currency"),
    sa.UniqueConstraint("user_id", "id", "currency"),
    sa.CheckConstraint(
        "account_type IN ('bank','cash','wallet','creditCard','savings')"
    ),
)
categories = entity(
    "categories",
    *display(),
    col("transaction_type"),
    col("sort_order", sa.Integer),
    sa.CheckConstraint("transaction_type IN ('income','expense')"),
    sa.UniqueConstraint("user_id", "id", "transaction_type"),
)
for table in (accounts, categories):
    sa.Index(
        "name_" + table.name,
        table.c.user_id,
        table.c.currency if table is accounts else table.c.transaction_type,
        sa.func.lower(table.c.name),
        unique=True,
    )


def amount():
    return [
        col("currency"),
        col("amount_minor", sa.BigInteger),
        sa.CheckConstraint("amount_minor>0"),
    ]


def account_ref(field):
    return sa.ForeignKeyConstraint(
        ["user_id", field, "currency"],
        ["accounts.user_id", "accounts.id", "accounts.currency"],
    )


def posting(required):
    return [
        *amount(),
        col("account_id", U),
        account_ref("account_id"),
        col("transaction_type"),
        C("category_id", U, nullable=not required),
        sa.ForeignKeyConstraint(
            ["user_id", "category_id", "transaction_type"],
            ["categories.user_id", "categories.id", "categories.transaction_type"],
        ),
    ]


rules = entity(
    "recurring_rules",
    *posting(True),
    col("frequency"),
    col("start_date", sa.Date),
    col("next_due_date", sa.Date),
    C("end_date", sa.Date),
    col("is_active", sa.Boolean),
    col("reminder", sa.Boolean),
    sa.CheckConstraint(
        "next_due_date>=start_date AND (end_date IS NULL OR end_date>=start_date)"
    ),
)
transactions = entity(
    "transactions",
    *posting(False),
    C("destination_account_id", U),
    account_ref("destination_account_id"),
    C("title", S),
    C("notes", S),
    C("payment_method", S),
    col("tags", sa.JSON),
    col("transaction_date", T),
    C("deleted_at", T),
    C("recurring_rule_id", U),
    C("occurrence_date", sa.Date),
    sa.ForeignKeyConstraint(
        ["user_id", "recurring_rule_id"],
        ["recurring_rules.user_id", "recurring_rules.id"],
    ),
    sa.UniqueConstraint("user_id", "recurring_rule_id", "occurrence_date"),
    sa.CheckConstraint("(recurring_rule_id IS NULL)=(occurrence_date IS NULL)"),
    sa.CheckConstraint(
        """(transaction_type='transfer' AND destination_account_id IS NOT NULL AND destination_account_id<>account_id AND category_id IS NULL AND recurring_rule_id IS NULL) OR (transaction_type IN ('income','expense') AND category_id IS NOT NULL AND destination_account_id IS NULL)"""
    ),
)
for field in (
    "currency",
    "account_id",
    "destination_account_id",
    "category_id",
    "transaction_type",
):
    sa.Index(
        "history_" + field,
        transactions.c.user_id,
        transactions.c[field],
        transactions.c.transaction_date,
        transactions.c.id,
    )
budgets = entity(
    "budgets",
    *amount(),
    C("category_id", U),
    sa.ForeignKeyConstraint(
        ["user_id", "category_id"], ["categories.user_id", "categories.id"]
    ),
    col("period_start", sa.Date),
    col("period_end", sa.Date),
    col("thresholds", sa.JSON),
    sa.CheckConstraint("period_end>period_start"),
    sa.UniqueConstraint(
        "user_id",
        "currency",
        "period_start",
        "category_id",
        postgresql_nulls_not_distinct=True,
    ),
)

changes = sa.Table(
    "sync_changes",
    meta,
    col("change_sequence", sa.BigInteger, primary_key=True),
    owner(),
    col("entity_type"),
    col("entity_id", U),
    col("operation"),
    col("entity_version", sa.Integer),
    col("payload", sa.JSON),
    col("created_at", T, server_default=sa.func.now()),
)
sa.Index(
    "sync_entity",
    changes.c.user_id,
    changes.c.entity_type,
    changes.c.entity_id,
    changes.c.change_sequence,
)
sa.Index("sync_cursor", changes.c.user_id, changes.c.change_sequence)
