# Android development
From mobile, use flutter pub get --enforce-lockfile. After editing lib/core/database/schema.drift, run dart run build_runner build and include the updated database.g.dart. An installed database migrates when opened. Follow docs/DATABASE.md before changing schemaVersion.

```powershell
dart format lib test
flutter analyze
flutter test
flutter build apk --debug
```

The APK is written under build/app/outputs/flutter-apk. The store identity still needs confirmation.

## Signed Android builds
The release variant reads android/key.properties and uses its separate signing key. The local keystore and properties file are Git-ignored. Back them up securely outside the checkout. Keep credentials private. On another machine, restore the keystore and set storeFile (relative to android or absolute), keyAlias, storePassword and keyPassword in android/key.properties. Debug builds use the normal Android debug key.

From mobile, run `flutter build apk --release --target-platform android-arm64` for ARM64 phones. Omit the target option for a universal APK. A release without SPENDWISE_API_URL uses offline mode. An installed debug build of the same package cannot take a release-signed update. Use the separate preview package to preserve its local data.

To build the separately installed Spendwise Preview, run these commands from mobile after Flutter dependency setup. Both build commands write app-release.apk, so copy the APK after each build.

```powershell
Push-Location android
.\gradlew.bat :app:assembleRelease '-PspendwisePreview=true' '-Ptarget-platform=android-arm64' '-Ptarget=lib/main.dart'
Pop-Location
Copy-Item build/app/outputs/flutter-apk/app-release.apk build/app/outputs/flutter-apk/Spendwise-Preview-arm64.apk
```

The preview uses app.spendwise.spendwise.preview and has separate storage. It uses the same release signing certificate as app.spendwise.spendwise.
