import os, tempfile
from uuid import uuid4
from pathlib import Path

tmp = tempfile.TemporaryDirectory()
os.environ["DP_DB"] = str(Path(tmp.name) / "test.db")
import pytest
from fastapi import HTTPException
from backend import agent, repository as db
from backend.schemas import Command
from backend.services import execute
from backend.routing import check
from backend.tools import invoke


@pytest.fixture(autouse=True)
def reset(monkeypatch):
    db.setup(True)
    monkeypatch.setattr(agent, "TEST", not os.getenv("LIVE_QWEN"))


def drain():
    for _ in range(32):
        if not agent.step():
            return
    assert False


def cmd(actor, action, target="E201", version=1, **kw):
    with db.transaction() as (_, d):
        execute(
            d,
            actor,
            Command(
                key=kw.pop("key", uuid4().hex),
                action=action,
                target=target,
                version=version,
                **kw,
            ),
        )
    drain()
    if os.getenv("LIVE_QWEN"):
        c = state()["cases"].get("E201", {})
        print(
            actor,
            action,
            c.get("state"),
            c.get("reason"),
            c.get("blocked"),
            c.get("active"),
            flush=True,
        )


def state():
    with db.transaction() as (_, d):
        return d


def case():
    return state()["cases"]["E201"]


def outage():
    cmd("SUP", "advance")
    cmd("R02", "incident", "R02", key="E201", reason="RIDER_UNAVAILABLE")
    assert case()["plan"]["rider"] == "R03", case().get("blocked")


@pytest.mark.parametrize("reject", [True, False])
def test_transfer(reject):
    outage()
    cmd("SUP", "approve")
    if reject:
        cmd("SUP", "advance")
        cmd("R03", "reject", reason="CAPACITY")
        assert case()["plan"]["rider"] == "R04"
        with pytest.raises(HTTPException):
            cmd("SUP", "approve")
        cmd("SUP", "approve", version=2)
    v = 1 + reject
    r = "R04" if reject else "R03"
    cmd(r, "accept", version=v)
    ids = ["S005", "S006", "S007"]
    cmd("R02", "handover", version=v, node="HUB", parcels=ids)
    assert state()["orders"]["S005"]["holder"] == "R02"
    with pytest.raises(HTTPException):
        cmd(r, "handover", version=v, node="N11", parcels=ids)
    cmd(r, "handover", version=v, node="HUB", parcels=ids)
    assert case()["state"] == "VERIFYING"
    assert all(state()["orders"][s]["rider"] == r for s in ids)
    cmd("SUP", "advance", minutes=840 - state()["now"])
    for s in ids:
        assert case()["state"] != "RESOLVED"
        cmd(r, "deliver", s, proof="P-" + s, collected=True)
    assert case()["state"] == "RESOLVED"


def test_customer():
    cmd("R01", "incident", "S001", key="E201", reason="CUSTOMER_UNAVAILABLE")
    with pytest.raises(HTTPException):
        cmd("C02", "confirm", version=0)
    cmd("C01", "confirm", version=0)
    cmd("SUP", "approve")
    cmd("R01", "accept")
    assert state()["orders"]["S001"]["state"] == "RETRY_SCHEDULED"
    cmd("SUP", "advance", minutes=190)
    cmd("R01", "deliver", "S001", proof="P-S001", collected=True)
    assert case()["state"] == "RESOLVED"


def test_invalid():
    outage()
    db.engine.dispose()
    assert case()["wait"] == "approval"
    for tool in ["commit_assignment", "change_cod", "tool_x"]:
        with pytest.raises(HTTPException):
            invoke(state(), case(), dict(case="E201", version=1, tool=tool), "AGENT")
    with pytest.raises(HTTPException):
        cmd("R03", "approve")
    cmd("SUP", "advance", minutes=15)
    assert case()["version"] == 2
    with pytest.raises(HTTPException):
        cmd("SUP", "approve")


def test_rollback():
    outage()
    before = state()
    with pytest.raises(RuntimeError):
        with db.transaction() as (cur, d):
            cur.execute("UPDATE branch SET body='{}'")
            raise RuntimeError
    assert state() == before
    cmd("R01", "arrive", "R01")
    assert case()["version"] == 2
    with pytest.raises(HTTPException):
        cmd("SUP", "approve")


def test_infeasible():
    with db.transaction() as (_, d):
        for r in ("R03", "R04"):
            d["fleet"][r]["capacity"] = 6
    cmd("R02", "incident", "R02", key="E201", reason="RIDER_UNAVAILABLE")
    assert case()["reason"] == "NO_FEASIBLE_ROUTE"


def test_bounds():
    for eta in [900, 1020]:
        check(7, 7, True, [900, 1020], eta)
    for units, available, eta in [
        (8, True, 900),
        (6, False, 900),
        (6, True, 899),
        (7, True, 1021),
    ]:
        with pytest.raises(HTTPException):
            check(7, units, available, [900, 1020], eta)


def test_api():
    from fastapi.testclient import TestClient
    from backend.api import app

    api = TestClient(app)
    assert (
        api.post("/login", json=dict(user="U-SUP", password="bad")).status_code == 401
    )
    token = api.post("/login", json=dict(user="U-R01", password="Welcome123!")).json()[
        "token"
    ]
    api.headers["Authorization"] = "Bearer " + token
    assert len(api.get("/state").json()["orders"]) == 4
    q = dict(
        action="incident", key="E101", target="S001", reason="CUSTOMER_UNAVAILABLE"
    )
    assert api.post("/command", json=dict(q, target="S008")).status_code == 403
    assert api.post("/command", json=q).status_code == 200
    for _ in range(3):
        assert api.post("/command", json=q).json()["replay"]
    assert api.post("/command", json=dict(q, reason="REFUSED")).status_code == 409
    assert len(state()["cases"]) == 1
    api.post("/logout")
    assert api.get("/state").status_code == 401


def test_collection():
    with pytest.raises(HTTPException):
        cmd("R01", "collect", "S002")
    cmd("R01", "arrive", "R01")
    cmd("R01", "collect", "S002")
    with pytest.raises(HTTPException):
        cmd("R01", "deliver", "S002")
    assert state()["orders"]["S002"]["holder"] == "R01"


@pytest.mark.parametrize("reason", ["REFUSED", "INCORRECT_ADDRESS", "COD_UNPAID"])
def test_return(reason):
    cmd("R01", "incident", "S001", key="E201", reason=reason)
    assert case()["plan"]["kind"] == "return"
    cmd("SUP", "approve")
    cmd("R01", "accept")
    assert case()["state"] == "VERIFYING"
    with pytest.raises(HTTPException):
        cmd("R01", "return", "S001", proof="RET-S001")
    cmd("R01", "arrive", "R01")
    cmd("R01", "return", "S001", proof="RET-S001")
    assert case()["state"] == "RESOLVED"


def test_missing_proof():
    outage()
    cmd("SUP", "approve")
    cmd("R03", "accept")
    for a in ["R02", "R03"]:
        cmd(a, "handover", node="HUB", parcels=case()["ids"])
    cmd("SUP", "advance", minutes=case()["deadline"] - state()["now"])
    assert case()["state"] == "ESCALATED" and case()["reason"] == "VERIFY_FAILED"


def test_timeout():
    cmd("R01", "incident", "S001", key="E201", reason="CUSTOMER_UNAVAILABLE")
    cmd("SUP", "advance", minutes=15)
    assert case()["reason"] == "CUSTOMER_TIMEOUT"


def test_bad_agent(monkeypatch):
    monkeypatch.setattr(
        agent, "select", lambda c, a: dict(case=c["id"], version=0, tool="change_cod")
    )
    cmd("R02", "incident", "R02", key="E201", reason="RIDER_UNAVAILABLE")
    assert case()["errors"] == 3 and case()["state"] == "ESCALATED"
    assert state()["orders"]["S005"]["holder"] == "R02"


def test_unavailable(monkeypatch):
    def fail(*_):
        raise agent.httpx.ConnectError("offline")

    monkeypatch.setattr(agent, "select", fail)
    cmd("R02", "incident", "R02", key="E201", reason="RIDER_UNAVAILABLE")
    assert "unavailable" in case()["blocked"]
    assert case()["plan"] is None


def test_create():
    from pydantic import ValidationError

    fields = dict(customer="C16", node="N16", rider="R01", start=840, end=1020)
    for invalid in [-1, 100001, 1.2]:
        with pytest.raises(ValidationError):
            cmd("SUP", "create", "S016", cod=invalid, **fields)
    for i, n in enumerate([900, 0, 1, 100000]):
        cmd("SUP", "create", f"S0{16 + i}", cod=n, **fields)
    assert state()["orders"]["S016"]["holder"] == "HUB"
    with pytest.raises(HTTPException):
        cmd("SUP", "create", "S016", **fields)


def test_session():
    from fastapi.testclient import TestClient
    from backend.api import app

    client = TestClient(app)
    token = client.post(
        "/login", json=dict(user="U-C01", password="Welcome123!")
    ).json()["token"]
    client.headers["Authorization"] = "Bearer " + token
    assert list(client.get("/state").json()["orders"]) == ["S001"]
    cmd("SUP", "advance", minutes=29)
    assert client.get("/state?poll=true").status_code == 200
    cmd("SUP", "advance", minutes=1)
    assert client.get("/state").status_code == 401


def test_inbox():
    outage()
    cmd("SUP", "approve")
    assert list(state()["inbox"]["R03"]) == ["E201.1.rider"]
    assert "R01" not in state()["inbox"]
    cmd("R03", "read", "E201.1.rider")
    assert state()["inbox"]["R03"]["E201.1.rider"]["read"]


def test_audit():
    import sqlite3

    outage()
    with db.transaction() as (cur, d):
        with pytest.raises(sqlite3.IntegrityError):
            cur.execute("DELETE FROM audit")
        assert "Welcome123!" not in str(cur.execute("SELECT * FROM audit").fetchall())


def test_twenty_capacity_scenarios():
    """BASE loads are 4 each. Cross product covers both receivers' free units."""
    from backend.seed import base
    from backend.tools import choices
    from backend.api import report
    from time import perf_counter

    durations = []
    solved = 0
    for cap3 in (4, 5, 6, 7, 8):
        for cap4 in (5, 6, 7, 8):
            d = base()
            d["fleet"]["R03"]["capacity"] = cap3
            d["fleet"]["R04"]["capacity"] = cap4
            expected = "R03" if cap3 >= 7 else "R04" if cap4 >= 7 else None

            def issue(actor, action, target="E201", **fields):
                execute(
                    d,
                    actor,
                    Command(
                        action=action,
                        key="E201" if action == "incident" else uuid4().hex,
                        target=target,
                        version=1,
                        **fields,
                    ),
                )
                c = d["cases"]["E201"]
                for _ in range(20):
                    allowed = choices(c)
                    if not allowed:
                        return c
                    start = perf_counter()
                    invoke(
                        d,
                        c,
                        dict(case="E201", version=c["version"], tool=allowed[0]),
                        "AGENT",
                    )
                    if allowed[0] == "solve_remaining_routes":
                        durations.append(perf_counter() - start)
                raise AssertionError("loop")

            c = issue("R02", "incident", "R02", reason="RIDER_UNAVAILABLE")
            if not expected:
                assert (
                    c["reason"] == "NO_FEASIBLE_ROUTE" and report(d)["escalated"] == 1
                )
                continue
            assert c["plan"]["rider"] == expected
            issue("SUP", "approve")
            issue(expected, "accept")
            for a in ["R02", expected]:
                issue(a, "handover", node="HUB", parcels=c["ids"])
            issue("SUP", "advance", "B01", minutes=120)
            for sid in c["ids"]:
                issue(expected, "deliver", sid, proof="P-" + sid, collected=True)
            assert c["state"] == "RESOLVED" and report(d)["resolved"] == 1
            solved += 1
    assert solved == 14 and max(durations) < 5
    print(
        "Capacity grid:",
        solved,
        "resolved,",
        20 - solved,
        "infeasible, max solve seconds",
        max(durations),
    )


def test_http_recovery():
    from fastapi.testclient import TestClient
    from backend.api import app
    import time

    api = TestClient(app)

    def login(a):
        token = api.post(
            "/login", json=dict(user="U-" + a, password="Welcome123!")
        ).json()["token"]
        api.headers["Authorization"] = "Bearer " + token

    def post(action, target="E201", **fields):
        q = dict(
            key="E201" if action == "incident" else uuid4().hex,
            action=action,
            target=target,
            version=1,
            **fields,
        )
        response = api.post("/command", json=q)
        assert response.status_code == 200, response.text
        drain()
        return q

    login("SUP")
    durations = []
    for _ in range(20):
        start = time.perf_counter()
        assert len(api.get("/state").json()["orders"]) == 15
        durations.append(time.perf_counter() - start)
    print("In-process 20 reads p95 seconds", sorted(durations)[18])
    post("incident", "R02", reason="RIDER_UNAVAILABLE")
    post("approve")
    login("R03")
    assert api.get("/state").json()["cases"]["E201"]["wait"] == "rider"
    post("accept")
    ids = case()["ids"]
    login("R02")
    post("handover", node="HUB", parcels=ids)
    login("R03")
    q = post("handover", node="HUB", parcels=ids)
    for _ in range(3):
        assert api.post("/command", json=q).json()["replay"]
    assert all(state()["orders"][s]["manifest"] == 2 for s in ids)
    login("SUP")
    post("advance", "B01", minutes=120)
    login("R03")
    for s in ids:
        post("deliver", s, proof="P-" + s, collected=True)
    assert case()["state"] == "RESOLVED"


def test_fixtures():
    from backend.simulation import seed_scenario

    seed_scenario("COL")
    cmd("R01", "collect", "S002")
    seed_scenario("E201")
    assert state()["now"] == 725 and case()["ids"] == ["S005", "S006", "S007"]
    drain()
    assert case()["plan"]["until"] == 740


def test_report():
    from backend.api import report

    cases = [dict(version=1, state="RESOLVED") for _ in range(4)]
    cases.extend([dict(version=v, state="ESCALATED") for v in (0, 1)])
    cases.extend([dict(version=0, state="OPEN") for _ in range(2)])
    delivered = [
        dict(state="DELIVERED", time=800 if i < 8 else 901, window=[700, 900])
        for i in range(10)
    ]
    assert report(
        dict(cases=dict(enumerate(cases)), orders=dict(enumerate(delivered)))
    ) == dict(resolved=4, open=2, escalated=2, feasible=5, delivered=10, onTime=8)
    assert not any(report(dict(cases={}, orders={})).values())


def test_gemini_selection(monkeypatch):
    import httpx

    monkeypatch.setattr(agent, "TEST", False)
    monkeypatch.setattr(agent, "GEMINI", True)
    monkeypatch.setattr(agent, "GEMINI_KEY", "placeholder")
    monkeypatch.setattr(agent, "MODEL", "test-model")
    replies = iter(['{"i":1}', '{"i":2}'])

    def generate(url, **kwargs):
        assert url.endswith("test-model:generateContent")
        assert kwargs["headers"]["x-goog-api-key"] == "placeholder"
        assert (
            kwargs["json"]["generationConfig"]["responseMimeType"] == "application/json"
        )
        return httpx.Response(
            200,
            request=httpx.Request("POST", url),
            json={"candidates": [{"content": {"parts": [{"text": next(replies)}]}}]},
        )

    monkeypatch.setattr(httpx, "post", generate)
    case = dict(
        id="example",
        event="RIDER_UNAVAILABLE",
        ids=["S001"],
        state="OPEN",
        reason="",
        excluded=[],
        version=1,
    )
    allowed = ["read_fleet", "read_shipment"]
    assert agent.select(case, allowed)["tool"] == "read_shipment"
    with pytest.raises(ValueError):
        agent.select(case, allowed)


def test_hosted_password(monkeypatch):
    from backend import api

    password = "private-test-password"
    monkeypatch.setattr(
        api.app.state, "demo_hash", db.hasher.hash(password), raising=False
    )
    with pytest.raises(HTTPException) as denied:
        api.login(api.Login(user="U-SUP", password="Welcome123!"))
    assert denied.value.status_code == 401
    assert api.login(api.Login(user="U-SUP", password=password))["actor"] == "SUP"


@pytest.mark.parametrize("live", [False, True])
def test_strategy_recovery(monkeypatch, live):
    if live:
        if os.getenv("LIVE_GEMINI") != "1":
            pytest.skip("Opt in with LIVE_GEMINI=1 for real model calls")
        from dotenv import dotenv_values

        key = (
            dotenv_values(".env.local").get("GEMINI_API_KEY")
            or os.environ["GEMINI_API_KEY"]
        )
        monkeypatch.setattr(agent, "GEMINI_KEY", key)
        monkeypatch.setattr(agent, "GEMINI", True)
        monkeypatch.setattr(agent, "PROVIDER", "Gemini")
        monkeypatch.setattr(agent, "MODEL", "gemini-3.5-flash-lite")
        monkeypatch.setattr(agent, "TEST", False)
    assert not db.postgres
    cmd("SUP", "advance")
    cmd("R02", "incident", "R02", key="E201", reason="RIDER_UNAVAILABLE")
    first = case()["plan"]
    assert first, case().get("blocked")
    assert {p["rider"] for p in first["options"].values()} == {"R03", "R04"}
    print(
        "Plan 1",
        first["source"],
        first["rider"],
        len(first["options"]),
        first["explanation"],
        flush=True,
    )
    cmd("SUP", "approve")
    cmd(first["rider"], "reject", reason="DECLINED")
    second = case()["plan"]
    assert second, case().get("blocked")
    print(
        "Plan 2",
        second["source"],
        second["rider"],
        len(second["options"]),
        second["explanation"],
        flush=True,
    )
    assert second["version"] == 2 and case()["wait"] == "approval"
    assert all(p["rider"] != first["rider"] for p in second["options"].values())
    assert case()["history"][0]["outcome"] == "REJECTED DECLINED"
    if live:
        assert all(
            p["source"] == "Gemini" and p["explanation"] for p in [first, second]
        )
    r = second["rider"]
    cmd("SUP", "approve", version=2)
    cmd(r, "accept", version=2)
    for a in ["R02", r]:
        cmd(a, "handover", version=2, node="HUB", parcels=case()["ids"])
    assert case()["state"] == "VERIFYING"
    cmd("SUP", "advance", minutes=840 - state()["now"])
    for sid in case()["ids"]:
        cmd(r, "deliver", sid, proof="P-" + sid, collected=True)
    assert case()["state"] == "RESOLVED"
    assert case()["timeline"][-1]["code"] == "RESOLVED"


def test_grounded_metrics():
    from backend.strategy import render_explanation

    p = dict(route={"S001": 875}, recovered=875, buffer=25)
    assert (
        render_explanation("By [arrival] with [margin] free", p)
        == "By 14:35 with 25 min free"
    )
    assert render_explanation("[margin] minutes left", p) == "25 min left"
    assert "999" not in render_explanation("Drive for 999 hours", p)


def test_transient_selection(monkeypatch):
    import httpx

    replies = iter([503, 200])

    def select(*args):
        httpx.Response(
            next(replies), request=httpx.Request("POST", "https://example.org")
        ).raise_for_status()
        return {"tool": "inspect_resources"}

    monkeypatch.setattr(agent, "select", select)
    monkeypatch.setattr(agent.time, "sleep", lambda n: None)
    assert agent.select_with_retry({}, [])[1] == 1


def test_select_nonfirst_route(monkeypatch):
    original = agent.select

    def pick(c, allowed):
        if allowed[0].startswith("recommend_"):
            return dict(
                tool=allowed[-1],
                case=c["id"],
                version=c["version"],
                why="Protect the confirmed window.",
            )
        return original(c, allowed)

    monkeypatch.setattr(agent, "select", pick)
    cmd("R02", "incident", "R02", key="E201", reason="RIDER_UNAVAILABLE")
    plan = case()["plan"]
    assert plan["selection"] == list(plan["options"])[-1] != "recommend_a"
    assert plan["route"] == plan["options"][plan["selection"]]["route"]
