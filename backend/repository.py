import os, json
from contextlib import contextmanager
from pathlib import Path
from sqlalchemy import create_engine
from argon2 import PasswordHasher
from .seed import base
from .config import DATABASE_URL, setting
from sqlalchemy.engine import make_url

postgres = bool(DATABASE_URL)
if postgres:
    url = make_url(DATABASE_URL)
    if url.drivername not in ("postgres", "postgresql", "postgresql+psycopg"):
        raise ValueError("DATABASE_URL must be a Postgres connection string")
    options = {"prepare_threshold": None, "connect_timeout": 12}
    if url.host and url.host.endswith(".neon.tech"):
        options["sslmode"] = (
            url.query.get("sslmode")
            if url.query.get("sslmode") in ("verify-full", "verify-ca")
            else "require"
        )
    engine = create_engine(
        url.set(drivername="postgresql+psycopg"),
        pool_pre_ping=True,
        pool_size=3,
        max_overflow=2,
        connect_args=options,
        hide_parameters=True,
    )
else:
    engine = create_engine("sqlite:///" + setting("DP_DB", "dispatch.db"))


class PostgresCursor:
    """Adapt the existing fixed qmark statements to psycopg bound parameters."""

    def __init__(self, cur):
        self.cur = cur

    def execute(self, sql, args=None):
        self.cur.execute(sql.replace("?", "%s"), args)
        return self.cur


hasher = PasswordHasher(memory_cost=16384, time_cost=2, parallelism=1)


def setup(reset=False):
    if postgres and reset:
        raise RuntimeError(
            "Fixture reset is restricted to local SQLite. Set DP_DB explicitly."
        )
    db = engine.raw_connection()
    try:
        cur = db.cursor()
        if postgres:
            cur.execute("SELECT pg_advisory_xact_lock(572214891)")
            cur.execute("CREATE SCHEMA IF NOT EXISTS dispatchpatch")
            cur.execute("SET LOCAL search_path TO dispatchpatch")
            cur.execute(Path(__file__).with_name("schema.postgres.sql").read_text())
            cur = PostgresCursor(cur)
        else:
            db.driver_connection.executescript(
                Path(__file__).with_name("schema.sql").read_text()
            )
            cur.execute("BEGIN IMMEDIATE")
        if reset:
            for table in ("branch", "accounts", "sessions", "receipts"):
                cur.execute("DELETE FROM " + table)
        if not cur.execute("SELECT id FROM branch").fetchone():
            d = base()
            cur.execute("INSERT INTO branch VALUES(1,?)", (json.dumps(d),))
            for actor in ["SUP", *d["fleet"], *(f"C{i:02}" for i in range(1, 17))]:
                cur.execute(
                    "INSERT INTO accounts VALUES(?,?)",
                    (actor, hasher.hash("Welcome123!")),
                )
            log(cur, d, "TEST-ADMIN", "", "BASE", "reset")
        db.commit()
    finally:
        db.close()


@contextmanager
def transaction():
    with engine.begin() as conn:
        cur = conn.connection.cursor()
        if postgres:
            cur.execute("SET LOCAL search_path TO dispatchpatch")
            cur = PostgresCursor(cur)
        else:
            conn.exec_driver_sql("BEGIN IMMEDIATE")
        query = "SELECT body FROM branch WHERE id=1" + (
            " FOR UPDATE" if postgres else ""
        )
        original = cur.execute(query).fetchone()[0]
        d = json.loads(original)
        yield cur, d
        encoded = json.dumps(d)
        if encoded != original:
            cur.execute("UPDATE branch SET body=? WHERE id=1", (encoded,))


def log(cur, d, actor, cid, action, result):
    cur.execute(
        "INSERT INTO audit(minute,actor,incident,version,action,result) VALUES(?,?,?,?,?,?)",
        (
            d["now"],
            actor,
            cid,
            d["cases"].get(cid, {}).get("version", 0),
            action,
            json.dumps(result),
        ),
    )


if __name__ == "__main__":
    import sys

    setup("--reset" in sys.argv)
