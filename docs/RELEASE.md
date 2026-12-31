# Android release verification

Use Flutter 3.44.4, JDK 21, Android SDK 36 and Build Tools 36.0.0. Run the checks from the repository root. See [mobile signing](../mobile/README.md) for the local keystore configuration. The keystore and properties file must stay private. Keep independent secure backups before distributing a signed APK.

```powershell
./scripts/check.ps1
./scripts/release.ps1
```

The first script checks the lockfile, formatting, analysis, default tests and debug build. The second builds a universal APK and an Android App Bundle, checks APK identity and alignment, verifies signatures and compares certificate digests. It prints SHA-256 file hashes. Only distribute files from a successful run. Do not build Preview or QA concurrently with release because they share Flutter output paths.

- Direct installation uses mobile/build/app/outputs/flutter-apk/app-release.apk.
- Play testing uses mobile/build/app/outputs/bundle/release/app-release.aab.
- A debug-signed installation of the same application ID cannot be updated with the release key. Keep the original ledger and use a separate QA installation for testing.
- Without an API URL the release is offline. Pass `-ApiUrl https://your-host.example/api/v1` only for an operational HTTPS server. Use [backend checks](../backend/README.md) with disposable PostgreSQL. With local Compose healthy, run `flutter test --dart-define=SYNC_TEST=true` from mobile to include the test-account sync round trip.

## Device profiling

Use a separate QA package for device checks. Its test entry point seeds two accounts and 10,000 transactions in a background in-memory SQLite database. Restart the process for a fresh ledger. No financial fixtures are imported by lib/main.dart. From mobile run the following before the final production build.

```powershell
flutter build apk --release --target-platform android-arm64 --target test_driver/large_ledger.dart
Copy-Item build/app/outputs/flutter-apk/app-release.apk build/app/outputs/flutter-apk/Spendwise-QA-arm64.apk
```

Confirm the package ID is app.spendwise.spendwise.qa with aapt before installing. Confirm the launcher label is Spendwise QA. Never distribute this test APK. After a QA build rerun the standard release script to restore the production artifact paths.

1. On a physical device, compare the first and subsequent Home, History and Analytics transitions. Scroll through rows, load more and search for entry 10000.
2. Open New transaction. Show and dismiss the keyboard, expand categories and change accounts. Confirm that Account is visible, Save remains reachable and no data changes without Save.
3. Measure the app's Flutter SurfaceView presentation timestamps during each gesture. Record the refresh period, distinguish pauses between gestures from animation gaps, and repeat before attributing delays to the application. In-memory tests do not measure disk latency.
4. With TalkBack and large text, check focus order, labels, validation announcements, chart alternatives and amount privacy. Repeat in both themes.

## Distribution checklist

Confirm the final package ID, version code, launcher branding, signing custody and privacy disclosures. Exercise installs and upgrades on the target Android versions using test data. Confirm export recovery before any installation changes on a device containing real data. Test the signed bundle on an internal track before public rollout. No store upload is part of these scripts.

The application uses sandboxed local SQLite storage. Balance hiding is a display preference. The privacy build encrypts the ledger independently with SQLCipher. Reports are unencrypted. Tokens use platform secure storage. Release builds restrict cloud transport to HTTPS. Server production mode disables OpenAPI and documentation routes and sets no-store, nosniff and HSTS on HTTPS responses. Production deployment still needs trusted TLS termination, backups, shared throttling, retention and monitoring.

## In-app update checks

Starting with 0.1.2+4, increment both the Android version code and the three-part version name for every release. Tag the matching commit vX.Y.Z. Upload the signed universal APK as Spendwise-Release-universal.apk and include concise plain-text notes. Use the same signing key. GitHub pre-releases with numeric tags are offered to everyone and labeled in the prompt. Use drafts for unpublished testing.

The app checks GitHub on launch or resume after 24 hours since a successful lookup. A manual check in Settings bypasses the daily limit, three-day reminder delay and skipped version. The app compares the highest eligible version among the first 100 releases to Android's installed version name. The privacy build downloads to private cache, verifies the release asset digest, package name, Android signing certificate and higher version code, and offers a save dialog. Missing digests fail closed. Users approve installation in Android. No update is installed silently.
