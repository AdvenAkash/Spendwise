FROM python:3.12-slim
COPY --from=ghcr.io/astral-sh/uv:0.12.13 /uv /bin/uv
WORKDIR /service
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-install-project && useradd --create-home api
COPY app app
COPY migrations migrations
COPY alembic.ini .
ENV PATH="/service/.venv/bin:$PATH" PYTHONDONTWRITEBYTECODE=1
USER api
CMD ["sh","-c","alembic upgrade head && exec uvicorn app.main:app --host 0.0.0.0 --port 8000 --no-access-log"]
