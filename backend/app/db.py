import os

from sqlalchemy import URL, create_engine
from sqlalchemy.orm import sessionmaker


def url():
    if os.getenv("DATABASE_URL"):
        return os.environ["DATABASE_URL"]
    return URL.create(
        "postgresql+psycopg",
        username=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        host=os.getenv("POSTGRES_HOST", "db"),
        database=os.environ["POSTGRES_DB"],
    )


engine = create_engine(url(), pool_pre_ping=True, hide_parameters=True)
Session = sessionmaker(engine)


def database():
    with Session.begin() as session:
        yield session
