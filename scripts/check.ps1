$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '../mobile')
try {
    flutter pub get --enforce-lockfile
    if ($LASTEXITCODE) { throw 'Dependency resolution failed' }
    dart format --output=none --set-exit-if-changed lib test test_driver
    if ($LASTEXITCODE) { throw 'Formatting check failed' }
    flutter analyze --no-pub
    if ($LASTEXITCODE) { throw 'Analysis failed' }
    flutter test --no-pub
    if ($LASTEXITCODE) { throw 'Tests failed' }
    flutter build apk --debug --no-pub
    if ($LASTEXITCODE) { throw 'Build failed' }
} finally {
    Pop-Location
}
