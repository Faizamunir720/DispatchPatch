"""Build distinct, independently checked alternatives and the planner's evidence."""

import json, re
from .routing import solve, validate, interval, start


def alternatives(d, c, first):
    options = {}
    signatures = set()
    failure = "NO_FEASIBLE_ROUTE"
    for objective in dict.fromkeys([first, "travel", "early finish", "priority"]):
        for rider in d["fleet"]:
            p = solve(
                d,
                c,
                early=objective == "early finish",
                only=rider,
                priority=objective == "priority",
            )
            if "error" in p:
                if "TIMEOUT" in p["error"]:
                    failure = p["error"]
                continue
            key = (rider, tuple(p["route"].items()))
            if key in signatures:
                continue
            validate(d, c, p)
            signatures.add(key)
            route = p["route"]
            if route:
                pickup = start(d, c, rider)[1] - d["now"]
                p.update(
                    pickup=pickup,
                    drive=p["minutes"] + pickup,
                    recovered=max(route[s] for s in c["ids"]),
                    finish=max(route.values()) + 5,
                    buffer=min(
                        min(interval(c, s, d["orders"][s])[1], 1135) - eta
                        for s, eta in route.items()
                    ),
                    spare=p["capacity"] - p["units"],
                )
            options["recommend_" + chr(97 + len(options))] = p
        if c["returning"]:
            break
    return options, failure


def context(c, allowed):
    seen = c.get("seen", {})
    data = {
        k: c.get(k)
        for k in (
            "event",
            "ids",
            "sender",
            "state",
            "reason",
            "excluded",
            "window",
            "response",
            "version",
        )
    }
    data["previous"] = [
        {k: p.get(k) for k in ("rider", "outcome", "objective", "drive", "buffer")}
        for p in c.get("history", [])
    ]
    data["free_units"] = seen.get("check_rider_availability")
    data["parcels"] = {
        s: {k: o.get(k) for k in ("holder", "units", "window", "attempts")}
        for s, o in seen.get("read_shipment", {}).items()
    }
    data["policy"] = seen.get("read_company_policies")
    data["initial_focus"] = seen.get("focus")
    data["options"] = seen.get("options", {})
    data["last_result"] = {k: c.get("last", {}).get(k) for k in ("action", "code")}
    data["actions"] = dict(enumerate(allowed))
    return (
        "Choose the next dispatch action by index. Investigate the most relevant unknown first. "
        "solve_priority prioritizes affected deliveries, solve_early_finish the whole shift, solve_remaining_routes driving time. "
        "When recommending, choose a listed feasible option. Protect tight deadlines, then favor earlier affected delivery and short drives. "
        "Account for previous declines and spare capacity. Times are minutes from midnight. recovered is last affected arrival, buffer is minimum remaining deadline margin, drive includes hub pickup. "
        "For a recommendation write a brief plain English operational explanation in why, including a tradeoff or the change after rejection. "
        "Use the exact placeholder [arrival] for the last affected arrival and [margin] for time to spare if quoting figures. Never print raw numbers, IDs, option labels or rider names. For a mandatory return explain the incident without placeholders. No invented facts, promises, instructions or claims of approval. No private reasoning. "
        + json.dumps(data, separators=(",", ":"))
    )


def render_explanation(text, p):
    """Only the verified solver may supply numeric claims."""
    if not text:
        return ""
    if re.search(r"\d|\boption\s+[a-z]\b|https?://", text, re.I):
        if not p["route"]:
            return ""
        text = "The route fits the load and reaches the affected stops by [arrival], with [margin] to spare at the tightest deadline."
    if p["route"]:
        text = re.sub(
            r"\[margin\]\s*(?:minutes?|mins?)\b", "[margin]", text, flags=re.I
        )
        h, m = divmod(p["recovered"], 60)
        text = text.replace("[arrival]", f"{h:02}:{m:02}").replace(
            "[margin]", f"{p['buffer']} min"
        )
    if "[" in text or "]" in text:
        return ""
    return " ".join(text.split())
