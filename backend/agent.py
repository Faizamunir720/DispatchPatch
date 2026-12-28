import os, json, time, copy, logging
import httpx
from pydantic import ValidationError
from fastapi import HTTPException
from .repository import transaction, log
from .policy import refresh, escalate, replan
from .tools import choices, invoke
from .schemas import Result
from .strategy import context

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
    recommendation = allowed[0].startswith("recommend_")
    prompt = context(c, allowed)
    schema = {
        "type": "object",
        "properties": {"i": {"type": "integer", "enum": list(range(len(allowed)))}},
        "required": ["i"],
        "additionalProperties": False,
    }
    if "inspect_resources" in allowed and len(allowed) == 3 and not c.get("returning"):
        prompt += " Choose the initial optimization focus in focus. All objectives will be compared before final selection."
        schema["properties"]["focus"] = {
            "type": "string",
            "enum": ["solve_priority", "solve_early_finish", "solve_remaining_routes"],
        }
        schema["required"].append("focus")
    if recommendation:
        schema["properties"]["why"] = {"type": "string"}
        schema["required"].append("why")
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
                options=dict(temperature=0, num_predict=160, num_ctx=4096),
                messages=[dict(role="user", content=prompt)],
            ),
            timeout=55,
            trust_env=False,
        )
        response.raise_for_status()
        choice = json.loads(response.json()["message"]["content"])
    if (
        type(choice) != dict
        or set(choice) != set(schema["required"])
        or type(choice["i"]) != int
        or choice["i"] not in range(len(allowed))
    ):
        raise ValueError
    why = choice.get("why", "")
    if not isinstance(why, str) or (
        recommendation and not 8 <= len(why.strip()) <= 320
    ):
        raise ValueError
    out = dict(
        tool=allowed[choice["i"]], case=c["id"], version=c["version"], why=why.strip()
    )
    if "focus" in choice:
        if choice["focus"] not in schema["properties"]["focus"]["enum"]:
            raise ValueError
        out["focus"] = choice["focus"]
    return out


def select_with_retry(c, allowed):
    for attempt in range(3):
        try:
            return select(c, allowed), attempt
        except httpx.HTTPStatusError as exc:
            if exc.response.status_code not in (500, 502, 503, 504) or attempt == 2:
                raise
            time.sleep(2 ** (attempt + 1))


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
    focus = None
    retries = 0
    failure = PROVIDER + " unavailable or timed out · " + MODEL
    try:
        # Human decisions and mandatory integrity checks have no discretionary model input.
        planned = c["seen"].get("focus")
        # Bundle mandatory evidence collection and the initial objective in one call.
        discretionary = (
            not c["seen"]
            or allowed[0].startswith("recommend_")
            or (allowed[0].startswith("solve_") and not planned)
        )
        source = ("Test adapter" if TEST else PROVIDER) if discretionary else "System"
        if not discretionary:
            target = planned if planned in allowed else allowed[0]
            if planned in allowed:
                source = PROVIDER
            raw = dict(tool=target, case=c["id"], version=c["version"])
        else:
            raw, retries = select_with_retry(c, allowed)
            focus = raw.pop("focus", None)
    except httpx.HTTPStatusError as exc:
        raw = None
        status = exc.response.status_code
        failure = f"{PROVIDER} request failed ({status})"
        if status == 429:
            failure = f"{PROVIDER} usage limit reached (429). Retry later."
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
                c["blocked"] = failure
                result = Result(ok=False, code=c["blocked"])
            elif elapsed > 60 or c["active"] > 180:
                escalate(c, "MODEL_TIMEOUT")
                result = Result(ok=False, code="MODEL_TIMEOUT")
            else:
                action = (
                    raw.get("tool") if raw.get("tool") in allowed else "INVALID_TOOL"
                )
                result = invoke(d, c, raw, "AGENT")
                if focus:
                    c["seen"]["focus"] = focus
                if action.startswith("recommend_"):
                    c["seen"]["candidate"]["source"] = source
                c["errors"] = 0
        except (ValidationError, HTTPException) as e:
            reason = getattr(e, "detail", "INVALID_SCHEMA")
            result = Result(ok=False, code=reason)
            c["errors"] = c.get("errors", 0) + 1
            if c["errors"] >= 3:
                escalate(c, reason)
            elif reason not in ("INVALID_TOOL", "INVALID_SCHEMA"):
                replan(c, reason)
        trace = c.setdefault("timeline", [])
        trace.append(
            dict(
                action=action,
                source=source,
                retries=retries,
                minute=d["now"],
                ok=result.ok,
                code=result.code,
                count=result.data.get("count"),
                rider=result.data.get("rider"),
                version=c["version"],
                seconds=round(elapsed, 1),
            )
        )
        c["timeline"] = trace[-60:]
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
                source=source,
                retries=retries,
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
