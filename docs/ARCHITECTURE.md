# Spendwise architecture
The Android client starts without a server. The app layer owns GoRouter and MaterialApp. Riverpod owns the single database connection and injects repository interfaces. Feature presentation watches providers. Pure Dart domain types enforce financial invariants. Data adapters map Drift rows to domain values. Add use cases when operations coordinate multiple repositories. Keep platform APIs behind adapters to allow iOS later.

SQLite in app support storage drives the UI through watched queries. Open it on a worker isolate. Surface startup failures through a safe retry view without printing SQL or resetting user data. Persist theme locally. No network, secret or cloud account is required. In Phase 6 a local write and outbox insert commit together. Push idempotently with version checks, surface conflicts, then apply pulled changes and advance the cursor atomically. Retry transient failures with bounded exponential backoff.

## Visual system
Use Material 3 and platform Roboto with tabular digits for amounts. Follow §4 colors, using lighter foregrounds on dark surfaces for contrast. Use a 4 dp grid, 16–24 dp gutters, 20 dp cards, minimum 48 dp controls and a constrained reading width. Use Material icons and labels, subtle fades and system reduced motion. Four destinations remain reachable at narrow widths. Empty states describe the data needed. Avoid decorative charts and fictional totals.

## Backend boundary (Phase 5)
One FastAPI process with modules for users, auth, accounts, categories, transactions, budgets, recurring and analytics. Routers accept Pydantic DTOs and inject a principal. Services own authorization, business rules and transaction scope. SQLAlchemy 2 repositories scope every query by owner. PostgreSQL enforces composite references and unique keys. Alembic manages upgrades. Use Argon2id, rotating refresh sessions and short-lived JWTs. Keep secrets in environment configuration. Add sync in Phase 6. Verify migrations, ownership and rollback with pytest against real PostgreSQL in Compose.

## Phase 2 offline ledger
The ledger feature coordinates accounts, categories, entries and dashboard snapshots. Riverpod exposes the Ledger interface, a reactive Book per selected month, and history streams per filter. LocalLedger runs parameterized Drift queries. A read transaction collects consistent account, category and posting data. Book applies integer credits and debits with BigInt totals. Account balances include all recorded dates and archived accounts. Monthly totals, recent activity and top spending use local calendar boundaries. The previous-month comparison uses the full previous calendar month.

History queries return the first 40 rows plus one to detect more results. Load more extends that window by 40 in a lazy list. Including the ID in the ordering keeps ties stable. Increasing the window re-reads earlier rows. This keeps live edits consistent at the cost of additional reads for deep scrolling. A dashboard refresh currently reads all live postings for one currency. Profile on-device before introducing cached balances.

## Phase 3 analytics
Only the analytics provider opts into compact postings in the existing Drift snapshot. The account list, category names, settings and postings are read from the same local ledger. Each new snapshot or period selection invalidates the Riverpod report. The pure Dart Report is the source for category totals, summary and time series. Future exports should reuse it.

The chart widgets convert integer ratios to bounded drawing coordinates only. Exact amounts always come from the original report. Up to ten time buckets appear together with previous and next controls for precise inspection. Category selection opens a bounded history query using the same zoned boundaries and category. Hidden balances suppress all charts and report values.

## Phase 4 planning and reports
Home and Settings open monthly budget and recurring views. Plans defines the local contract. LocalPlans validates owner, denomination, account, category and due dates. The app observes the current profile and month, deriving spend from the same Book used on Home. Budget thresholds are independent of the fixed status boundaries. Android notifications are opt-in. They contain no transaction amount, category or account. The next reminder is scheduled around 09:00 in the profile zone using an inexact Android alarm. The boot receiver restores scheduled alarms.

The report screen requests the filtered live history and prepares a separate Report scoped to those entries. A shared preview precedes format selection, local file saving and native sharing. Large previews, file encoding, CSV parsing and row validation run on worker isolates. Spreadsheet cells use protected text so exact decimals survive spreadsheet precision limits. PDF embeds the bundled Roboto font and includes cash-flow and category charts. The Android document picker handles storage destinations.

CSV import matches mapped names to active local accounts and categories. Duplicate IDs and matching transaction fingerprints are flagged in preview. Commit rechecks fingerprints inside a Drift transaction and uses normal ledger writes. All selected valid rows commit together. The app never imports automatically.

## Phase 5 implementation
The FastAPI application assembles typed request models, authentication dependencies, financial resource routes and analytics. SQLAlchemy Core tables and owner-scoped query functions share a request-scoped SQLAlchemy session. FastAPI closes its transaction before sending the response. Idempotency receipts commit with their writes. A user-row lock serializes financial mutations per owner. Analytics streams projections from the ledger and uses integer arithmetic. The mobile application still has no server dependency.

## Phase 6 optional cloud sync
SQLite remains the UI source. SyncView and its Riverpod controller live under mobile/lib/features/sync. SyncStore maps typed ledger fields to the API and manages the durable queue. SyncClient uses Dio with redirects disabled. A single controller runs one attempt at a time on sign-in, app startup, resume and manual request. While active it checks every minute, backing off from 5 seconds to 5 minutes after failures. Android does not need a running service. Suspended work resumes when the app opens.

A linked device first replays uncertain requests, then pulls pages to reconcile existing categories, pushes batches of 50 in dependency order and checks for subsequent changes. Each page commits its data and cursor together. Server conflicts leave local values visible. Settings lets the user compare values, apply the cloud snapshot or base a new write on the reviewed version. Another intervening change returns to review.

FastAPI serializes financial writes per user. PostgreSQL triggers capture ordinary REST and sync writes in the same transaction. Savepoints isolate individual invalid operations. Reads remain scoped to the authenticated user. Ledger snapshots include tags, thresholds and reminder flags. Local appearance, privacy, alert delivery receipts and regional settings stay on the device.
## Phase 7 rendering and data access
Keyboard insets belong to a wrapper around the editor. The field list is rebuilt when form state changes and reused across inset changes. The history screen delays nonempty search input for 200 ms and cancels pending work on disposal or clearing. Successful incoming sync writes invalidate only the relevant Drift tables. Echoes advance the cursor without broadcasting another ledger update.

The dashboard groups postings by source, destination, category, kind and month bucket in SQLite. Recent selections use creation time with row ID as a tie breaker. Detailed analytics retains individual postings. Monetary sums split positive amounts into high and low 32-bit parts in SQLite and recombine them with BigInt in Dart. This keeps groups of large amounts exact without asking SQLite to sum full-width minor units directly.


### History and editor transitions
When Load more increases the query limit, History watches the previous page while waiting for the larger result. The same list remains mounted through loading or retry, preserving the visible row. Changing search or filters clears the previous page. The editor clears prior focus so dismissing it does not reopen search. A repaint boundary isolates its scrollable fields from keyboard-driven viewport changes. The large-ledger QA entry point reports Flutter build and raster durations in microseconds without field values.

## Daily expense reminders
The Settings editor validates one to three distinct times. ExpenseReminderService requests notification permission only on an enabled save, replaces the device schedule and persists the selection in SQLite. If scheduling or storage fails it attempts to restore the previous alarms. The app reconciles saved reminders on startup and when the ledger time zone changes. A saved disabled schedule clears stale alarms, while a fresh installation skips notification setup. During a settings refresh, the monitor waits for the latest database value so the previous schedule cannot overwrite a save. Android handles repeat delivery and boot recovery. The dedicated expense_check_in channel and negative IDs -100 through -102 separate these reminders from planning alerts. They use inexact alarms, do not depend on cloud sync and never include amounts or account names.

## Android privacy boundary
A FlutterFragmentActivity owns AndroidX biometric authentication, optional FLAG_SECURE and a native shield on pause, cold start and two minutes of inactivity when locking is enabled. Android 13+ also disables recents screenshots. Authentication uses Android device credentials or biometrics. No app-specific PIN is stored. Locking hides the UI, while the SQLCipher key is accessible to the running app independently of authentication. The security controls and update preferences remain on the device. GitHub updates require digest and Android package checks before saving, then Android handles installation.

## Phase 9 quick entry and history
The calculator returns a Money value using integer arithmetic. A template fills the same editor used for new manual entries. The editor validates the final draft and writes only on Save. Category favourites sort ahead of other quick picks without changing the underlying category order.

History combines space-separated search terms across the title, notes, category, type, source and destination account, payment method and tags. Terms are bound SQL parameters. Calendar markers show activity across the active currency regardless of other filters. Selecting a day adds a ledger-time-zone date range to the current history query. Start a swipe on the category icon toward the right to edit or on the action menu toward the left to confirm deletion. The tap menu and undo remain available.

## Phase 10 financial planning
Analytics opens Plan & review for all accounts in the active currency. Its period controls are independent of the analytics filters. Review reuses the report provider and civil dates in the ledger time zone. The current week starts Monday. The current month and week end today, while last month covers the full calendar month. Transfers do not contribute to expenses. Days with no recorded expenses exclude today. Hidden amounts suppress all three tabs.

Daily allowance divides the nonnegative remainder of the overall monthly budget by days left including today, rounding down in minor units. Category budgets may overlap the overall budget and are never added. The month-end estimate extrapolates spending recorded through today at the elapsed daily average, rounded to the nearest minor unit. It does not predict unrecorded bills.

Goals record manual totals independently of transactions. Bills use the existing recurring entry confirmation flow. Projection windows start today and exclude the corresponding date one or twelve months ahead. Short months clamp to the last day. Only active, outstanding subscription expenses within the window and on or before the rule end date count. An overdue entry remains visible until confirmed. Advance reminders use the ledger time zone at 9 am and fall back to the due day when configured too late. Android delivery is inexact.

## Phase 12A loans and IOUs
Analytics → Plan & review → Loans tracks principal and manually entered interest for loans, lending and borrowing. Each recorded EMI advances the calendar one month from the original anchor, clamped for shorter months. A manual payment records progress independently of any bank transaction. Reviewers can undo the most recent payment.

## Phase 12B financial position
Worth uses signed account balances including credit cards once, adds the latest manual valuations and outstanding amounts lent and deducts outstanding loans and borrowing. The user should omit holdings already counted in account balances. Billing cycle estimates use a clamped closing day and a user-specified payment window. A permission-gated 9 am reminder schedules the next due date when the app opens. Record card payments as transfers.

## Android notifications since v0.1.12
The GitHub APK omits the Phase 12C notification reader and its platform channel. Expense, budget, recurring and card alerts use outbound notifications. The release script checks the packaged manifest for notification access and SMS permissions.

## Phase 12D profile and transaction boundaries
A secure catalog maps local names to generated identifiers. The Personal profile retains the original database path, SQLCipher key and optional session slot. A change of active profile replaces the root Riverpod scope, cancels reminders and masks the launcher snapshot before the active ledger reloads. The profile boundary separates data for one device owner. All profiles share device authentication.

Transaction actions open local receipt and equal-split details. The payer is the ledger owner. Remainder minor units are assigned to the payer then participants in input order. Settling a share tracks status only. A changed expense total requires explicit recalculation. Profiles, loan progress, manual valuations, attachments and split details have no new cloud endpoints.

## Phase 12.1 stabilization
Home totals aggregate in SQLite using split integer sums. The latest account and most recent income and expense categories come from separate indexed lookups with a row ID tie breaker. Normal history skips search-only joins. Switching currency clears account and amount filters before parsing the new precision. Tab taps and swipes release input focus, and the editor handles its own keyboard insets while the underlying tab stays at full height.

Profile switching opens the destination file and checks its preferences before touching device reminders or selecting it. A failed selection reconciles reminder schedules and the widget. The startup catalog and display preferences load concurrently. Existing encrypted ledgers with missing keys fail closed.

Backup preview decrypts and validates a single profile using an in-memory database in a worker isolate. Restore uses batches of up to 250 rows per table within the existing transaction so a failed batch rolls back all changes.
