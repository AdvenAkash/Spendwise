# Spendwise API

The mobile app continues to use SQLite independently. The server requires PostgreSQL 17, Python 3.12 and the locked dependencies. Docker Desktop can provide everything except the PowerShell setup step.

## Local launch

From the repository root run the setup script once. It writes independent random secrets to an ignored .env file and preserves any existing file.

```powershell
./scripts/setup-backend.ps1
docker compose up -d --build --wait
Invoke-RestMethod http://127.0.0.1:8000/api/v1/ready
docker compose exec api alembic current
```

Open [interactive documentation](http://127.0.0.1:8000/docs). Register with a test email, display_name and a password of 12 to 128 characters. Use Authorize with the returned access token. Copy the ID from GET /api/v1/users/me if you want to seed two example categories for this development user.

```powershell
docker compose exec api python -m app.seed
docker compose stop
```

The database uses the project volume. Keep the original credentials for subsequent starts. Migrations run on startup. Use docker compose exec api alembic upgrade head for manual upgrades and alembic check to check model drift.

## Development and verification

Use a disposable PostgreSQL database. Integration tests create and delete their own generated users. The following commands run from backend/ with uv installed. The test database port must be available.

```powershell
uv sync --frozen --python 3.12
$env:POSTGRES_PASSWORD = python -c "import secrets;print(secrets.token_hex(32))"
$env:JWT_SECRET = python -c "import secrets;print(secrets.token_hex(32))"
$env:DATABASE_URL = "postgresql+psycopg://postgres:$($env:POSTGRES_PASSWORD)@127.0.0.1:55439/postgres"
docker run --rm -d --name spendwise-test -e POSTGRES_PASSWORD -p 127.0.0.1:55439:5432 postgres:17-alpine
do { Start-Sleep 2; docker exec spendwise-test pg_isready -U postgres } until ($LASTEXITCODE -eq 0)
uv run alembic upgrade head
uv run alembic check
uv run ruff format --check app tests migrations
uv run ruff check app tests
uv run mypy app
uv run pytest -q
docker stop spendwise-test
```

Close the test shell before launching Compose again so test credentials do not override .env. For a new migration run `uv run alembic revision --autogenerate -m description` against an up-to-date development database and review the generated changes before applying.

## Deployment limits

Compose is a local development configuration. Use TLS termination with a trusted proxy, HTTPS probes, managed secrets and ENVIRONMENT=production for deployment. Production mode rejects HTTP. The authentication limiter counts 30 attempts per client IP per minute in each process. A deployment with multiple workers needs a shared edge limit. Plan retention for expired sessions and write receipts, database backups, access policies and key rotation before release.
