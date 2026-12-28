"""Run against a local API configured for the same Neon branch."""

from hashlib import sha256
import httpx
from backend.repository import engine, postgres
from backend import agent


def exists(token):
    with engine.connect() as conn:
        assert conn.connection.driver_connection.pgconn.ssl_in_use
        return conn.exec_driver_sql(
            "SELECT count(*) FROM dispatchpatch.sessions WHERE token=%s AND actor='SUP'",
            (sha256(token.encode()).hexdigest(),),
        ).scalar_one()


if __name__ == "__main__":
    assert postgres and engine.url.host.endswith(".neon.tech")
    with httpx.Client(
        base_url="http://127.0.0.1:8000", timeout=60, trust_env=False
    ) as client:
        token = (
            client.post("/login", json={"user": "U-SUP", "password": "Welcome123!"})
            .raise_for_status()
            .json()["token"]
        )
        client.headers["Authorization"] = f"Bearer {token}"
        try:
            assert exists(token) == 1
            state = client.get("/state").raise_for_status().json()
            assert len(state["fleet"]) == 4 and len(state["orders"]) == 15
            print("PASS TLS, Neon session, 4 riders, 15 shipments")
        finally:
            client.post("/logout").raise_for_status()
        assert exists(token) == 0 and client.get("/state").status_code == 401
        print("PASS session deleted, old token rejected (401)")
    if agent.GEMINI and not agent.TEST:
        result = agent.select(
            dict(
                event="RIDER_UNAVAILABLE",
                ids=["S001"],
                state="OPEN",
                version=0,
                reason="",
                excluded=[],
                id="probe",
            ),
            ["read_fleet", "read_shipment"],
        )
        print("PASS Gemini selected", result["tool"])
    else:
        print("SKIP Gemini (not configured)")
