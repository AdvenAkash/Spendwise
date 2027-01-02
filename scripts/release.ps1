param(
    [string] $Sdk = $env:ANDROID_HOME,
    [string] $BuildTools = '36.0.0',
    [string] $ApiUrl = ''
)

$ErrorActionPreference = 'Stop'
if (!$Sdk) { $Sdk = Join-Path $env:LOCALAPPDATA 'Android/Sdk' }
$tools = Join-Path $Sdk "build-tools/$BuildTools"
$defines = @()
if ($ApiUrl) {
    $uri = [uri]$ApiUrl
    if (!$uri.IsAbsoluteUri -or $uri.Scheme -ne 'https' -or !$uri.Host -or
        $uri.UserInfo -or $uri.Query -or $uri.Fragment) {
        throw 'Supply a plain HTTPS API base URL without credentials, query or fragment.'
    }
    $defines += "--dart-define=SPENDWISE_API_URL=$($ApiUrl.TrimEnd('/'))"
}

Push-Location (Join-Path $PSScriptRoot '../mobile')
try {
    if (!(Test-Path android/key.properties)) { throw 'Missing local release signing configuration. See mobile/README.md.' }
    flutter pub get --enforce-lockfile
    if ($LASTEXITCODE) { throw 'Locked dependencies failed' }
    flutter build apk --release --no-pub @defines
    if ($LASTEXITCODE) { throw 'APK build failed' }
    $apk = 'build/app/outputs/flutter-apk/app-release.apk'
    $manifest = & "$tools/aapt.exe" dump badging $apk
    if ($LASTEXITCODE -or !($manifest -match "^package: name='app.spendwise.spendwise'") -or
        ($manifest -match 'application-debuggable|application-testOnly')) {
        throw 'Check release package ID and debug flags'
    }
    $xml = & "$tools/aapt.exe" dump xmltree $apk AndroidManifest.xml
    if ($LASTEXITCODE -or !($xml -match 'android.permission.POST_NOTIFICATIONS') -or
        ($xml -match 'BIND_NOTIFICATION_LISTENER_SERVICE|NotificationListenerService|android\.permission\.(READ|RECEIVE)_SMS')) {
        throw 'Check notification permissions and services in the packaged Android manifest'
    }
    $signature = & "$tools/apksigner.bat" verify --verbose --print-certs $apk
    if ($LASTEXITCODE -or ($signature -match 'CN=Android Debug') -or
        !($signature -match 'Verified using v[23] scheme .*: true')) {
        throw 'Release signature check failed'
    }
    $signature | Select-String 'certificate SHA-256 digest'
    & "$tools/zipalign.exe" -c -P 16 4 $apk
    if ($LASTEXITCODE) { throw 'APK alignment failed' }

    flutter build appbundle --release --no-pub @defines
    if ($LASTEXITCODE) { throw 'Bundle build failed' }
    $bundle = 'build/app/outputs/bundle/release/app-release.aab'
    $verification = jarsigner '-J-Duser.language=en' -verify $bundle
    if ($LASTEXITCODE -or !($verification -match '^jar verified\.') -or
        ($verification -match 'contains unsigned entries')) { throw 'Bundle signature check failed' }
    $apkDigest = (($signature -match 'certificate SHA-256 digest: ')[0] -split ': ')[-1]
    $certificate = keytool '-J-Duser.language=en' -printcert -jarfile $bundle
    if ($LASTEXITCODE -or !$apkDigest -or
        !(($certificate -replace ':','') -match "SHA256\s+$apkDigest$")) {
        throw 'Bundle and APK signing certificates differ'
    }
    $verification | Select-Object -First 10
    Get-FileHash -Algorithm SHA256 -Path $apk,$bundle | Format-List
} finally {
    Pop-Location
}
