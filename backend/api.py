import json, secrets, time, threading, copy
from contextlib import asynccontextmanager
from hashlib import sha256
from fastapi import FastAPI, Header, HTTPException
from fastapi.responses import JSONResponse
from fastapi.exceptions import RequestValidationError
from argon2.exceptions import VerifyMismatchError
from . import agent
from .config import setting, DATABASE_URL, GEMINI_KEY
from .repository import setup, transaction, log, hasher
from .schemas import Login, Command
from .services import execute
from .policy import load, require, END


@asynccontextmanager
async def lifespan(app):
    app.state.demo_hash = None
    if setting("DP_HOSTED") == "1":
        if not DATABASE_URL or not GEMINI_KEY or not agent.GEMINI or agent.TEST:
            raise RuntimeError(
                "Set DATABASE_URL, GEMINI_API_KEY and DP_ADAPTER=gemini. Remove DP_DB."
            )
        password = setting("DP_DEMO_PASSWORD")
        if not 16 <= len(password) <= 128:
            raise RuntimeError(
                "Set a private DP_DEMO_PASSWORD of 16 to 128 characters."
            )
        app.state.demo_hash = hasher.hash(password)
    setup()
    stop = threading.Event()
    worker = threading.Thread(target=agent.run, args=(stop,), daemon=True)
    worker.start()
    yield
    stop.set()
    agent.wake.set()


app = FastAPI(title="DispatchPatch · B01", lifespan=lifespan)


@app.exception_handler(RequestValidationError)
async def invalid(request, e):
    return JSONResponse(
        status_code=422,
        content={
            "detail": ", ".join(str(x["loc"][-1]) + " " + x["type"] for x in e.errors())
        },
    )


def digest(t):
    return sha256(t.encode()).hexdigest()


@app.post("/login")
def login(q: Login):
    with transaction() as (cur, d):
        a = q.user.removeprefix("U-")
        row = cur.execute("SELECT hash FROM accounts WHERE actor=?", (a,)).fetchone()
        try:
            if (
                row
                and hasher.verify(
                    getattr(app.state, "demo_hash", None) or row[0], q.password
                )
                and q.user.startswith("U-")
            ):
                token = secrets.token_urlsafe()
                cur.execute(
                    "INSERT INTO sessions VALUES(?,?,?,?)",
                    (digest(token), a, time.time(), d["now"]),
                )
                log(cur, d, a, "", "login", "OK")
                return {"token": token, "actor": a}
        except VerifyMismatchError:
            pass
        log(cur, d, "anonymous", "", "login", "DENIED")
    raise HTTPException(401, "Invalid credentials")


def auth(cur, d, header, poll=False):
    token = digest(header.removeprefix("Bearer "))
    row = cur.execute(
        "SELECT actor,seen,minute FROM sessions WHERE token=?", (token,)
    ).fetchone()
    require(
        row and time.time() - row[1] < 1800 and d["now"] - row[2] < 30,
        "Sign in again",
        401,
    )
    if not poll:
        cur.execute(
            "UPDATE sessions SET seen=?,minute=? WHERE token=?",
            (time.time(), d["now"], token),
        )
    return row[0]


@app.post("/logout")
def logout(authorization: str = Header("")):
    with transaction() as (cur, d):
        a = auth(cur, d, authorization)
        cur.execute(
            "DELETE FROM sessions WHERE token=?",
            (digest(authorization.removeprefix("Bearer ")),),
        )
        log(cur, d, a, "", "logout", "OK")
    return {"ok": True}


def report(d):
    cases = list(d["cases"].values())
    delivered = [o for o in d["orders"].values() if o["state"] == "DELIVERED"]
    resolved = sum(c["state"] == "RESOLVED" for c in cases)
    return dict(
        resolved=resolved,
        escalated=sum(c["state"] == "ESCALATED" for c in cases),
        open=sum(c["state"] not in END for c in cases),
        feasible=sum(bool(c["version"]) for c in cases),
        delivered=len(delivered),
        onTime=sum(o["window"][0] <= o["time"] <= o["window"][1] for o in delivered),
    )


@app.get("/state")
def state(authorization: str = Header(""), poll: bool = False):
    with transaction() as (cur, d):
        a = auth(cur, d, authorization, poll)
        v = dict(
            actor=a,
            now=d["now"],
            revision=d["revision"],
            branch=d["branch"],
            inbox=d["inbox"].get(a, {}),
            cases={},
            orders={
                s: o
                for s, o in d["orders"].items()
                if a in ("SUP", o["customer"], o["rider"])
            },
        )
        if a == "SUP":
            logs = cur.execute(
                "SELECT * FROM audit WHERE seq >= (SELECT max(seq) FROM audit WHERE actor='TEST-ADMIN') ORDER BY seq DESC"
            )
            v.update(
                audit=[
                    dict(
                        zip(
                            (
                                "seq",
                                "minute",
                                "actor",
                                "case",
                                "version",
                                "action",
                                "result",
                            ),
                            row,
                        )
                    )
                    for row in logs
                ],
                report=report(d),
                agent="TEST ADAPTER · no AI"
                if agent.TEST
                else agent.PROVIDER + " · " + agent.MODEL,
            )
        v["fleet"] = {
            r: dict(**f, load=load(d, r))
            for r, f in d["fleet"].items()
            if a in ("SUP", r)
        }
        for key, c in d["cases"].items():
            if a == "SUP":
                v["cases"][key] = {
                    k: b for k, b in c.items() if k not in ("seen", "last")
                }
            elif (
                c["wait"] == "customer"
                and c["ids"][0] in v["orders"]
                and a.startswith("C")
            ):
                v["cases"][key] = {
                    k: c[k]
                    for k in (
                        "id",
                        "event",
                        "version",
                        "ids",
                        "wait",
                        "expires",
                        "state",
                    )
                }
            elif c["plan"] and (
                (a == c["plan"]["rider"] and c["wait"] in ("rider", "handover"))
                or (a == c["sender"] and c["wait"] == "handover")
            ):
                v["cases"][key] = dict(
                    {
                        k: c[k]
                        for k in (
                            "id",
                            "event",
                            "version",
                            "ids",
                            "wait",
                            "expires",
                            "state",
                        )
                    },
                    kind=c["plan"]["kind"],
                    window=c["plan"].get("window"),
                    signed=a in c["plan"].get("acks", {}),
                )
                v["cases"][key]["expires"] = min(c["expires"], c["plan"]["until"])
        return v


@app.post("/command")
def command(q: Command, authorization: str = Header("")):
    with transaction() as (cur, d):
        a = auth(cur, d, authorization)
        payload = q.model_dump_json()
        cid = (
            q.key
            if q.action == "incident"
            else q.target
            if q.target in d["cases"]
            else ""
        )
        try:
            row = cur.execute(
                "SELECT actor,payload,result FROM receipts WHERE id=?", (q.key,)
            ).fetchone()
            if row:
                require(row[:2] == (a, payload), "KEY_CONFLICT")
                return dict(**json.loads(row[2]), replay=True)
            changed = copy.deepcopy(d)
            execute(changed, a, q)
            d.update(changed)
            receipt = dict(key=q.key, target=q.target, case=cid, revision=d["revision"])
            cur.execute(
                "INSERT INTO receipts VALUES(?,?,?,?)",
                (q.key, a, payload, json.dumps(receipt)),
            )
            log(
                cur,
                d,
                a,
                cid,
                q.action,
                dict(**receipt, reason=q.reason, proof=q.proof, version=q.version),
            )
            agent.wake.set()
            return receipt
        except HTTPException as e:
            log(cur, d, a, cid, q.action, e.detail)
            error = e
    raise error
