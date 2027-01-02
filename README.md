<p align="center">
  <img src="docs/spendwise.svg" width="88" alt="Spendwise logo">
</p>

<h1 align="center">Spendwise</h1>

<p align="center">
  <strong>Track today's expenses. See where the month is going.</strong><br>
  A personal finance app for Android that works offline from the first launch.
</p>

<p align="center">
  <a href="https://github.com/AdvenAkash/Spendwise/releases/latest/download/Spendwise-Release-universal.apk"><img src="https://img.shields.io/badge/Download_APK-4F46E5?style=for-the-badge&amp;logo=android&amp;logoColor=white" height="44" alt="Download APK for Android"></a>
  <br>
  <sub>Latest stable release · Android 7.0+ · Universal APK · <a href="https://github.com/AdvenAkash/Spendwise/releases">All releases</a></sub>
</p>

<p align="center">
  <a href="QUICKSTART.md"><strong>Quick start</strong></a> ·
  <a href="docs/ARCHITECTURE.md">Architecture</a> ·
  <a href="docs/API.md">API &amp; CSV</a> ·
  <a href="docs/RELEASE.md">Android builds</a>
</p>

---

## A day with Spendwise

**On the way to work** · Tap **+** to record coffee against your wallet. Move money between accounts without counting a transfer as spending.

**After lunch** · Open **Analytics** and tap a category to see the purchases behind its total. Switch the balance trend to a single account or compare spending across periods.

**In the evening** · Choose up to three daily reminders to catch purchases you missed. Check your monthly budget and review upcoming recurring payments.

Swipe left to move from **Home → Transactions → Analytics → Settings**. Swipe right to go back one tab, or tap any tab in the bottom bar.

In **Settings → Personalize**, choose an accent, enable AMOLED black in dark mode, or choose which cards appear below Monthly Summary. You can also adjust amount animations and haptic feedback.

Long-press the Android home screen and choose **Widgets → Spendwise**. Add **Today** for a date shortcut or **Monthly Summary** for current-month income and expenses. To share amounts with your launcher, enable **Show amounts on Monthly Summary widget** in Personalize and save. App lock, screen protection and hidden amounts override this choice. Tap the widget to open Spendwise and refresh the snapshot.

| What you want to do | Where to go |
| --- | --- |
| Check balances and monthly cash flow | Home |
| Track loan instalments, lending and borrowing | Analytics → Plan & review → Loans |
| Review investments, card cycles and estimated net worth | Analytics → Plan & review → Worth |
| Split an expense you paid or attach a receipt | Transaction actions → Split & receipt |
| Switch between separate ledgers | Settings → Local profiles |
| Review optional Android payment notifications | Settings → Payment suggestions |
| Review spending patterns, daily allowance and projected monthly expenses | Analytics → Plan & review → Review |
| Track savings manually without changing account balances | Analytics → Plan & review → Goals |
| Check upcoming bills and subscription costs | Analytics → Plan & review → Bills |
| Find a payment, correct an entry or undo a deletion | Transactions |
| Set spending limits and review recurring items | Budgets and Recurring |
| Preview a CSV import or share a CSV, Excel or PDF report | Settings → Reports & import |
| Change the theme, hide balances or customize notifications | Settings |

## Using the planning tools

Track loan principal and interest manually. Each payment advances one EMI. Record cash movements separately and use a transfer for credit card payments. Update investment values by tapping the holding. Keep holdings and loan balances separate from assets and debts already counted in your accounts.

To split an expense you paid, enter the other participants and tick each person as they repay you. Receipts support one JPEG, PNG or PDF up to 2 MiB per entry. Save a copy to open a PDF. These local details are included in the active ledger’s encrypted backup. Back up each profile separately. Anyone who unlocks the app can switch profiles.

Payment suggestions are optional. Android notification access can expose private messages. Select only the supported payment apps you want to review. Matching English INR notifications are held temporarily in memory. Review the amount, account and category before saving. See [privacy details](PRIVACY.md).

## Run on Android

With Flutter 3.44.4, JDK 21 and Android SDK 36 installed, connect an Android device or start an emulator. From the repository root, run

```sh
cd mobile
flutter pub get --enforce-lockfile
flutter run
```

Choose the Android device if prompted. [The quick start](QUICKSTART.md) covers USB setup, your first transaction, tests and optional sync.

## Where your data lives

Spendwise saves entries to SQLite on your device. You can use the app without signing in, creating an environment file or running a server. Amounts use integer minor units so calculations stay precise.

**Sync is optional.** Linking a ledger sends its existing entries to the configured server. The default release runs offline. Balance hiding only changes the display. The released v0.1.3 ledger and ordinary reports are unencrypted. Version 0.1.4 adds SQLCipher encryption, optional app lock and recovery-key backups in **Settings → Privacy & backup**. Read the [privacy policy](PRIVACY.md) before using real data.

## Inside the repository

| Directory | Contents |
| --- | --- |
| [mobile](mobile/README.md) | Flutter, Riverpod, GoRouter and Drift · [SQLite schema](docs/DATABASE.md) |
| [backend](backend/README.md) | Optional FastAPI service, PostgreSQL and Alembic migrations |
| [scripts](scripts/) | Local checks, backend setup and Android release verification |
| [workflows](.github/workflows/) | GitHub Actions checks for Android and the API |

## App updates

From version 0.1.2, Spendwise checks public GitHub releases when you open or resume the app, including pre-releases. You can also use **Settings → Check for updates**. The request sends no ledger data or sign-in credentials. GitHub receives standard connection details such as your IP address. Tracking expenses works offline. In v0.1.3, **Update now** opens the browser. Version 0.1.4 verifies the download before offering to save the APK. Open the downloaded file to approve the update without uninstalling Spendwise.

## License

Spendwise is available under the [MIT License](LICENSE). Third-party components retain their own licenses, including the [Roboto font](mobile/assets/roboto_license.txt).
