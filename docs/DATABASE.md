# Data model

## SQLite v5 — local expense reminders
The singleton expense_reminders table holds an enabled flag and a sorted comma-separated list of one to three distinct minutes since local midnight (0–1439). An absent row means disabled. Fresh installs and upgrades from versions 1–4 start with no reminders. This preference is device-only and excluded from the financial sync queue. Existing notification receipts and recurring rules are unchanged.

## Schema history
SQLite v1 is the initial migration. Drift creates the full schema on first open, enables foreign keys on each connection and rejects unknown versions. Preserve prior schemas and test upgrades with populated files before bumping the version. Never wipe on failure.

- Profiles are local owners with currency, locale and timezone. One settings row selects a profile and stores appearance. Generate UUID v4 keys on device.
- Each owner has many accounts and categories. Opening balances are signed, including card debt. Archive referenced records. Category kind distinguishes the two Gifts defaults.
- Transactions reference a source account and optionally a matching category. A transfer has a distinct destination and no category. Both accounts must share currency and owner. Soft delete with deleted_at. Index owner/date, accounts and category for history.
- Budgets cover [start, end) per currency, month and optional expense category. Recurring rules link an account and category. A unique occurrence per rule and scheduled date prevents double posting even after deletion.
- Store UTC instants as epoch milliseconds and calendar dates as local ISO dates. Use integer minor units with currency-specific precision. Derive balances from opening plus inflows minus outflows excluding deleted rows. Transfers affect each side once and never enter cash flow. Sum with checked integers or BigInt, grouped by currency.
- Cloud users add email, display name and password hash. One user owns many refresh sessions (hashed token, expiry, revocation) and ordered sync changes (entity, operation, version, sequence). Map local ownership explicitly at opt-in. Outbox, attachments and notification receipts arrive with their features.

## Version 2
Fresh installs and v1 upgrades seed 22 expense and nine income categories per profile. A transactional upgrade adds entry_tags with a case-insensitive composite key (transaction_id, tag) and an index on tag, and privacy with one hidden flag per profile. Existing IDs, themes, opening balances and ledger rows survive upgrades. Soft deletion retains tags. Updating an entry replaces its tags in the same transaction. Version checks reject stale edits and undo attempts.

The selected profile currency limits reads. Changing currencies preserves account denominations. A source balance increases on income, decreases on expenses and outgoing transfers, and a destination increases on incoming transfers. Negative card balances represent debt. Archived records stay addressable by history and cannot be selected for fresh postings. Local calendar dates use the configured IANA zone, with UTC milliseconds for storage.

## Phase 3 read model
Schema version 2 is unchanged. Analytics reads active postings for the current owner and currency, including archived account history. No aggregate tables or stored balances. Opening balances apply before the earliest posting because the schema has no effective date for them. Earlier postings establish the first bucket's opening balance. A transaction exactly at the exclusive end belongs to the next period.

## Version 3
Upgrade from v1 through the existing v2 step or directly from v2. Add budgets.thresholds (empty comma-separated list by default), recurring_rules.reminder (off by default) and budget_receipts. A receipt is keyed by budget ID and integer threshold, with a timestamp in UTC milliseconds. Each budget belongs to one owner, currency and month. An overall budget has no category. The existing unique indexes prevent two budgets for one scope.

Inserting a recurring occurrence and advancing next_due_date share a transaction. The (recurring_rule_id, occurrence_date) unique constraint survives soft deletion. Rule updates cannot rewind past an existing occurrence. Local start and end dates are inclusive. A completed rule retains the first due date after the end. No cloud or import staging tables were added.

## PostgreSQL 17 backend
Alembic revision b270bb9d2519 creates users, refresh_sessions, accounts, categories, transactions, budgets, recurring_rules and write_receipts. Tenant references constrain owner plus related ID with currency or category type where applicable. Monthly scope uniqueness treats NULL category IDs as equal. Currency amounts use signed BIGINT minor units. Transactions have version, deleted_at, JSON tags and unique occurrences. User deletion cascades through owner foreign keys. Access checks include the session ID and revocation status. Only a digest of each refresh token is retained. Financial write receipts include a request digest and replayable response and are sensitive user data.

## Phase 6
SQLite schema v4 adds three internal tables via core/database/sync_schema.dart on creation and upgrade. sync_state binds one local profile to the API address and authenticated user ID, records cursor and completion time and suppresses trigger feedback inside incoming transactions. sync_queue coalesces writes by entity kind and ID. Revisions distinguish subsequent edits from a frozen operation awaiting acknowledgement. Conflicts retain the remote snapshot for review. sync_versions maps device IDs to server IDs and stores the last accepted cloud version independently of the local transaction edit counter. Matching predefined categories can have different UUIDs on each installation. Local financial inserts and updates enqueue only after opt-in. Transaction soft deletion and undo use the same path.

PostgreSQL migration phase6_sync backfills existing rows in dependency order and installs financial change triggers. sync_changes stores JSON snapshots, including deletion markers. Its global sequence can contain gaps for any one user. Indexes cover user and cursor, and latest version by user, kind and ID. Successful operations use write_receipts. The history and receipts currently grow until account deletion. Any future retention policy must support devices with old cursors.

## Encrypted storage and portable backup (development)
Phase 10 uses logical schema v7. A secure random 256-bit key is held through Android secure storage. SQLCipher is selected by the sqlite3 native asset hook. Before Drift opens a plaintext ledger, a worker switches to DELETE journaling, exports to an encrypted sibling, copies user_version, checks table counts, reopens with the key, verifies integrity and foreign keys, then renames the sibling over the original. Failed conversion stops startup. Older apps cannot open converted ledgers. Do not downgrade or clear storage to fix startup errors.

Portable .swbackup files contain the SPENDWISE-1: header, AES-256-GCM nonce, ciphertext and tag. The header is authenticated. The schema-v7 JSON snapshot includes the local ledger and preferences, excluding sync state and credentials. Each export generates an independent random 256-bit recovery key. Files are capped at 32 MiB. Validation uses an isolated database. Restore requires an empty unlinked ledger, confirms replacement of defaults and runs as one transaction. Device security settings stay local.


## Phase 9 ledger shortcuts
SQLite v6 adds favourite_categories, keyed by category ID, and entry_templates, keyed by template ID with a unique case-insensitive name per profile and currency. Template links enforce the profile, currency and account relationships of the originating transaction. Entry dates, deletion flags, recurrence and sync metadata are never copied. Templates do not contribute to balances or reports.

Encrypted backups now include both tables. A v5 backup restores with empty shortcut tables. Older clients cannot import v6 backups. Do not downgrade a migrated ledger.

## Phase 10 planning storage
SQLite v7 adds savings_goals with a profile reference, currency, name, positive target, nonnegative saved total in minor units and optional civil deadline. A saved total may exceed the target. The optional rule_details row uses the recurring rule ID as its primary key, cascades on deletion and stores a display label, subscription flag and reminder lead of 0, 1, 3 or 7 days. Existing rules default to an empty label, ordinary recurrence and same-day reminders. Rule and detail edits commit together.

The upgrade from v6 is additive. Earlier versions run their existing migrations first. Encrypted v7 snapshots include both tables. Versions 5 and 6 restore with empty planning tables and existing goals block restore into an occupied ledger. Older apps cannot restore v7 backups. Keep a pre-upgrade backup before testing.

## Phase 12 encrypted finance records
SQLite v8 adds finance_items, scoped by owner, currency and type. Each record holds one JSON document and a revision used to reject stale edits and deletes. Loan amounts and repayment components use integer minor units. The v8 encrypted backup includes these records, validates them during restoration and accepts v5 through v7 with no finance records. These local records stay outside the sync queue.

## Phase 12B–D records
Within each encrypted ledger, finance_items stores card cycles by account, manually updated investment holdings, shared expense snapshots and receipts by transaction ID. Receipt contents are base64 inside the encrypted record with a 2 MiB input limit and a 17 MiB aggregate encoded limit. Portable backups are per active profile, capped at 32 MiB after JSON serialization. Soft deletion retains local details for undo. Exported receipt copies are unencrypted.

## Phase 12.1 derived indexes
The logical schema and backup format remain at v8. Opening a ledger ensures ledger_recency on active transactions by owner, currency and creation time and finance_scope on finance records by owner, currency and kind. The first open of an existing database incurs index creation work.
