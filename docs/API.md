# Spendwise REST contract
Phase 5 implements /api/v1 locally at http://127.0.0.1:8000 with Swagger UI at /docs and OpenAPI at /openapi.json. Deployment requires HTTPS.

| Resources | Methods |
| --- | --- |
| /health, /ready | GET liveness, dependency readiness |
| /auth/register, /auth/login, /auth/refresh, /auth/logout | POST |
| /users/me | GET, PATCH, DELETE |
| /accounts, /categories, /transactions, /budgets, /recurring | GET collection, POST create, GET, PATCH or DELETE /{id} |
| /transactions/{id} | GET |
| /analytics/{overview,category-breakdown,cash-flow,trends} | GET |
| /sync/push, /sync/pull (Phase 6) | POST operations, GET after cursor |

Use bearer access tokens for private routes. Derive ownership from the principal. Reject foreign references. POST /transactions accepts client UUID id, account_id, transaction_type, positive integer amount_minor, currency, UTC transaction_date and optional fields listed in the OpenAPI schema. Return 201 with the stored resource and version. PATCH includes expected version. DELETE returns 204 and retains a tombstone. Archive referenced categories and accounts.

Lists return items and next_cursor with bounded limit and stable date/id ordering. Filter by half-open date interval, account, category, kind and currency. Require a single report currency. Scope Idempotency-Key to owner and operation. Replay matching responses and reject changed payloads. Return error objects with code, safe message and field errors for 422 validation, 401 expired credentials, 404 inaccessible resources, 409 conflicts and 429 throttling. Push returns per-operation outcomes. Pull returns changes and next cursor.

Phase 2 remains fully local. Account, category, preference and transaction writes use SQLite. No HTTP endpoints or credentials are needed.

The mobile app calculates analytics offline. The optional server exposes the analytics routes above.

## Phase 4 local file contract
No server endpoints. CSV files use UTF-8, comma separators and a header. Default headings are Date, Type, Amount, Currency, Account, Destination, Category, Title, Notes, Method, Tags and ID. Map Date, Type, Amount and Account. Use an existing matching Category for income or expense, or a distinct Destination for transfer. Amounts are positive major-unit decimal strings. Omitted currency uses the active currency. Dates accept YYYY-MM-DD or ISO timestamps. Tags use commas inside a quoted CSV field. Import allocates new local UUIDs.

## Phase 5 details
- Register returns a bearer access JWT, refresh JWT, token_type and expires_in. Login uses email and password. Refresh and logout receive refresh_token. Refresh replaces the session. Logout revokes the session and returns 204. GET/PATCH /users/me covers display_name, timezone and default_currency. DELETE removes this user and all their records.
- POST accepts an optional UUID and defaults to a new server UUID. The financial routes accept Idempotency-Key on POST, PATCH and DELETE. PATCH requires version plus changed fields. DELETE requires the version query parameter. Use the current resource version for each new write. Soft-deleted transactions are absent from ordinary reads. A referenced recurring rule is deactivated on deletion.
- List responses use items and next_cursor. Send the cursor URL-encoded and keep the same filters and sort. Default page size 40, maximum 100. Sort asc or desc by transaction time or creation time and ID. Transaction filters include account_id (either side), category_id, currency, transaction_type, start inclusive and end exclusive with offsets, search (title, notes, category), tag and inclusive min_minor and max_minor.
- Analytics requires currency and start and end calendar dates in the profile timezone, end exclusive. Choose daily, weekly or monthly interval. The maximum is 3,660 days. Category comparison uses the immediately preceding equal number of days. Share is expressed in tenths of a percent. Savings rate is null without income. Trends and cash-flow return the same bucket series with net and combined closing balance.
- Errors contain error.code (HTTP status string), error.message and error.fields (validation paths).

## Phase 6 sync
Both routes under /api/v1 require a bearer token.

POST /sync/push accepts an operations array of 1–100 items. Each item has a fresh UUID operation_id, entity_type (categories, accounts, recurring_rules, budgets or transactions), UUID entity_id, integer base_version (zero for creation), operation (upsert or delete) and data. Send the full writable resource for an upsert. Use an empty object for transaction deletion. Use upsert with the tombstone version for undo. Accounts and categories use is_archived. Monetary fields are integer minor units.

The results array follows request order. Each item contains operation_id and status. Applied writes include version. Conflict or rejection includes reason and the current owner-scoped remote snapshot when available. Retry an uncertain write with the identical operation ID and body. A changed request requires a new ID. Invalid envelopes return 422. Valid envelopes isolate individual resource errors.

GET /sync/pull?cursor=0&limit=100 returns changes, next_cursor and has_more. Maximum page size is 500. Each change has change_sequence, entity_type, entity_id, entity_version, operation and payload. Follow the returned cursor only after persisting the page. A 401 permits one refresh attempt before requiring sign-in again.

## Production transport
Set ENVIRONMENT=production before application startup. HTTP requests return 400. HTTPS responses include Strict-Transport-Security with a one-year lifetime. The service sets Cache-Control no-store and X-Content-Type-Options nosniff. The OpenAPI schema and interactive documentation are available only outside production. Terminate TLS at a trusted edge and restrict forwarded headers to the trusted proxy. The versioned sync and ledger contracts are unchanged.
