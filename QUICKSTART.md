# Spendwise quick start

[← Back to Spendwise](README.md)

## 1. Connect an Android device

Install Flutter stable 3.44.4 (Dart 3.12.2), JDK 21 and Android SDK 36 with Platform Tools. Start an Android emulator or enable **Developer options → USB debugging** on your phone. Connect a data cable, unlock the phone and approve the debugging prompt.

Open a terminal at the root of your checkout and run

```sh
flutter doctor -v
flutter devices
```

Resolve any Android toolchain errors before continuing. Chrome and Edge may appear in the list. Choose the entry marked **Android**.

## 2. Launch Spendwise

```sh
cd mobile
flutter pub get --enforce-lockfile
flutter run
```

With several devices connected, use `flutter run -d DEVICE_ID`, replacing `DEVICE_ID` with the ID printed by Flutter. Press **q** in the terminal to stop the debug session.

> **No pubspec.yaml file found?** Run Flutter project commands from `mobile/`. The repository root contains the Android app and its optional server.
>
> **Signature mismatch?** An existing release and a debug build can share a package name. Use an emulator or another device for development. Uninstalling can erase the local ledger.

## 3. Try the offline ledger

1. Tap **Add account**, choose a name and enter an opening balance of 100.
2. Tap **+**, choose an expense category and save an expense of 5 against that account.
3. Check that the balance is 95 and the purchase appears in **History**. Reopen the app offline to check persistence.

For a daily check-in, open **Settings → Expense reminders**, turn on reminders and tap a time to edit it. Use **Add time** or the minus button to choose one to three times. Tap **Save** and allow notifications.

Reminders start off. The suggested times are 1 PM and 8 PM in the time zone shown in Settings. They repeat even on days you record expenses. Android may delay delivery to conserve battery.

## 4. Check your development setup

From `mobile/`, run

```sh
flutter analyze
flutter test
flutter build apk --debug
```

The debug APK is at `mobile/build/app/outputs/flutter-apk/app-debug.apk` relative to the repository root. PowerShell users can run `./scripts/check.ps1` from the root for the complete mobile checks.

## Optional · Try sync on a USB device

Use a test ledger. **Signing in or registering links your ledger and uploads its entries to the server.** Follow the [backend guide](backend/README.md) to start Docker Compose and verify readiness. The setup script creates a private local environment file on first use.

With Android Platform Tools on your PATH, run these commands from the repository root. Replace both occurrences of `DEVICE_ID`.

```sh
adb -s DEVICE_ID reverse tcp:8000 tcp:8000
cd mobile
flutter run -d DEVICE_ID
```

Open **Settings → Cloud sync** and register a test account. The debug app uses `http://127.0.0.1:8000/api/v1`. Repeat the port forwarding command after reconnecting USB. Signing out pauses sync and retains the device ledger.

To run the optional two-ledger test with the API running, use `flutter test --dart-define=SYNC_TEST=true` from `mobile/`. It creates and removes a temporary account. See [release verification](docs/RELEASE.md) for HTTPS configuration and signed builds.
