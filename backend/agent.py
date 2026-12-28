import os, json, time, copy, logging
import httpx
from pydantic import ValidationError
from fastapi import HTTPException
from .repository import transaction, log
from .policy import refresh, escalate, replan
from .tools import choices, invoke
from .schemas import Result

from .config import GEMINI_KEY, setting
from threading import Event

wake = Event()
GEMINI = setting("DP_ADAPTER", "gemini" if GEMINI_KEY else "ollama") == "gemini"
PROVIDER = "Gemini" if GEMINI else "Ollama"
MODEL = (
    setting("GEMINI_MODEL", "gemini-3.5-flash-lite")
    if GEMINI
    else setting("DP_MODEL", "qwen3:0.6b")
)
TEST = os.getenv("DP_ADAPTER") == "test"


def select(c, allowed):
    if TEST:
        return dict(tool=allowed[0], case=c["id"], version=c["version"])
    # Index encoding keeps constrained decoding cheap on CPU-only machines.
    last = c.get("last", {})
    obs = last.get("data", {})
    if last.get("action") in ("read_shipment", "read_fleet"):
        obs = list(obs)
    prompt = (
        f"Recover {c['event']} {c['ids']}. {c['state']} v{c['version']} {c['reason']} exclude {c['excluded']}. Confirmed {c.get('window')}. Last: {last.get('action')} {last.get('code')} {str(obs)[:160]}. Choose safe next tool index: "
        + str(dict(enumerate(allowed)))
    )
    schema = {
        "type": "object",
        "properties": {"i": {"type": "integer", "enum": list(range(len(allowed)))}},
        "required": ["i"],
        "additionalProperties": False,
    }
    if GEMINI:
        if not GEMINI_KEY:
            raise httpx.HTTPError("Missing Gemini key")
        schema["properties"]["i"] = {
            "type": "integer",
            "minimum": 0,
            "maximum": len(allowed) - 1,
        }
        response = httpx.post(
            f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent",
            headers={"x-goog-api-key": GEMINI_KEY},
            json={
                "contents": [{"parts": [{"text": prompt}]}],
                "generationConfig": {
                    "responseMimeType": "application/json",
                    "responseJsonSchema": schema,
                },
            },
            timeout=55,
            trust_env=False,
        )
        response.raise_for_status()
        choice = json.loads(
            response.json()["candidates"][0]["content"]["parts"][0]["text"]
        )
    else:
        response = httpx.post(
            "http://127.0.0.1:11434/api/chat",
            json=dict(
                model=MODEL,
                think=False,
                stream=False,
                format=schema,
                options=dict(temperature=0, num_predict=48, num_ctx=2048),
                messages=[dict(role="user", content=prompt)],
            ),
            timeout=55,
            trust_env=False,
        )
        response.raise_for_status()
        choice = json.loads(response.json()["message"]["content"])
    if (
        type(choice) != dict
        or set(choice) != {"i"}
        or type(choice["i"]) != int
        or choice["i"] not in range(len(allowed))
    ):
        raise ValueError
    return dict(tool=allowed[choice["i"]], case=c["id"], version=c["version"])


def step():
    with transaction() as (_, d):
        todo = [c for c in d["cases"].values() if choices(c)]
        if not todo:
            return False
        c = min(todo, key=lambda x: x.get("turn", 0))
        stamp = (d["revision"], d["now"], copy.deepcopy(c))
        allowed = choices(c)
    start = time.monotonic()
    raw = {}
    try:
        # Human decisions and mandatory integrity checks have no discretionary model input.
        if len(allowed) == 1 and allowed[0] in (
            "verify_resolution",
            "commit_assignment",
            "confirm_parcel_handover",
            "check_candidate_feasibility",
            "request_rider_acknowledgment",
            "initiate_parcel_handover",
        ):
            raw = dict(tool=allowed[0], case=c["id"], version=c["version"])
        else:
            raw = select(c, allowed)
    except httpx.HTTPError:
        raw = None
    except (ValueError, IndexError, KeyError, TypeError):
        pass
    elapsed = time.monotonic() - start
    with transaction() as (cur, d):
        cid = c["id"]
        c = d["cases"].get(cid)
        if stamp != (d["revision"], d["now"], c):
            return True
        c["turn"] = time.time()
        c["active"] = c.get("active", 0) + elapsed
        action = "selection"
        try:
            if raw is None:
                c["blocked"] = PROVIDER + " unavailable or timed out · " + MODEL
                result = Result(ok=False, code=c["blocked"])
            elif elapsed > 60 or c["active"] > 180:
                escalate(c, "MODEL_TIMEOUT")
                result = Result(ok=False, code="MODEL_TIMEOUT")
            else:
                action = (
                    raw.get("tool") if raw.get("tool") in allowed else "INVALID_TOOL"
                )
                result = invoke(d, c, raw, "AGENT")
                c["errors"] = 0
        except (ValidationError, HTTPException) as e:
            reason = getattr(e, "detail", "INVALID_SCHEMA")
            result = Result(ok=False, code=reason)
            c["errors"] = c.get("errors", 0) + 1
            if c["errors"] >= 3:
                escalate(c, reason)
            elif reason not in ("INVALID_TOOL", "INVALID_SCHEMA"):
                replan(c, reason)
        c["last"] = dict(action=action, **result.model_dump())
        log(
            cur,
            d,
            "TEST ADAPTER" if TEST else "AGENT",
            cid,
            action,
            dict(
                **result.model_dump(),
                seconds=round(elapsed, 3),
                wait=c["wait"],
                reason=c["reason"],
            ),
        )
        refresh(d)
    return True


def run(stop):
    while not stop.is_set():
        wake.clear()
        try:
            if step():
                continue
        except Exception:
            logging.exception("Worker error")
            stop.wait(5)
            continue
        wake.wait()
