# Spendwise privacy policy

This describes the Android build with Settings → Privacy & backup. The published v0.1.3 release uses ordinary SQLite, has no app lock or encrypted backup, and opens update links in a browser.

## What stays on your device

The optional Monthly Summary widget masks amounts by default. If you enable widget amounts, Android and your home-screen launcher receive the formatted monthly income and expense totals. Anyone who can see the home screen may see them. App lock, screen protection and hiding amounts in Spendwise mask the widget. The Today shortcut never displays financial data.

Spendwise stores the accounts, entries, categories, notes, tags, budgets, recurring rules and preferences you enter. The default app works offline without registration. There are no advertising or analytics integrations in the app. The project maintainers do not receive your ledger through ordinary offline use.

The privacy build uses SQLCipher for the local ledger. A randomly generated database key is protected by Android secure storage. Existing databases are converted on first open. The app cannot recover the device key after you clear its data. Device compromise, an unlocked session, or copying an export can expose information.

App lock asks Android to verify your identity. Anyone authorized to unlock your device may also unlock Spendwise. Spendwise does not receive biometric templates or your device PIN. Screen protection reduces capture on supported devices. Notifications may appear on the lock screen.

## Profiles and attachments

Local profiles separate encrypted ledgers on the same device. They share app access, screen protection, appearance and launcher preferences. Anyone who unlocks Spendwise can switch ledgers. Back up each profile separately. Switching clears pending suggestions and payment app selections and replaces reminders for the active ledger.

Manual investments, loans, billing details, split participants and attached receipts are local and included in encrypted backups. They are excluded from cloud sync. Removing an entry can retain attachments with its history for undo. Remove an attachment separately to discard it. Your original files and exported copies remain outside Spendwise. Android file providers and pickers may cache selected files.

## Optional payment suggestions

Notification detection starts off. Android notification access can expose the contents of other apps’ notifications. Spendwise filters by your selected payment app packages before reading message text. It looks for supported English INR payment patterns locally. It keeps up to 40 pending amounts, directions, source apps, timestamps and random identifiers in memory for review for up to 24 hours. Suggestions can be missed, incorrect or duplicated. Check each entry before saving it. Raw message text is never saved or sent. Saved transactions follow normal ledger rules. Deselect all sources to clear suggestions and revoke notification access in Android settings to stop delivery.

## Network requests

On launch or resume, Spendwise checks public GitHub releases unless a successful check occurred in the last 24 hours. You can also check manually. GitHub and its delivery providers receive network metadata including your IP address. The update request contains no financial records or sign-in credentials. See [GitHub’s privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

Only builds with a configured sync endpoint can link a cloud account. Linking sends account information and financial records to that service. Its operator controls server storage, retention and deletion. Signing out stops synchronization and retains the local ledger.

## Exports, backups and deletion

You choose where to save or share files. CSV, spreadsheet and PDF reports are unencrypted. Other apps, storage providers and recipients may retain copies. Each encrypted backup has a separate recovery key. Keep the key in a password manager apart from the file. Clipboard and keyboard services may see text you copy or paste.

Spendwise retains records on your device until removed. Deleting a transaction can retain a record for sync and undo. Backups may contain those records. Android app backup is disabled in the manifest. Clearing app storage or uninstalling removes local app data. This does not delete external files, shared copies or cloud records. Delete those separately and contact your sync provider for cloud deletion.

For privacy questions use [Spendwise on GitHub](https://github.com/AdvenAkash/Spendwise). Never post financial records, credentials, recovery keys or backups in a public issue.
