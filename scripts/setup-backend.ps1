$ErrorActionPreference='Stop'
$file=Join-Path $PSScriptRoot '../.env'
if (Test-Path -LiteralPath $file) { throw 'Existing .env preserved. Configure missing variables manually.' }
function New-SpendwiseSecret {
    $buffer=New-Object byte[] 48
    $rng=[Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($buffer) } finally { $rng.Dispose() }
    return [Convert]::ToBase64String($buffer)
}
$settings = @(
    'POSTGRES_USER=spendwise'
    'POSTGRES_DB=spendwise'
    "POSTGRES_PASSWORD=$(New-SpendwiseSecret)"
    "JWT_SECRET=$(New-SpendwiseSecret)"
    'API_PORT=8000'
    'ENVIRONMENT=development'
)
[IO.File]::WriteAllLines($file, $settings)
