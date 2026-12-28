from fastapi import HTTPException

END = {"RESOLVED", "ESCALATED"}


def require(ok, reason="WRONG_STATE", code=409):
    if not ok:
        raise HTTPException(code, reason)


def permit(ok):
    require(ok, "FORBIDDEN", 403)


def load(d, r, skip=None):
    held = sum(o["units"] for o in d["orders"].values() if o["holder"] == r)
    reserved = sum(
        sum(d["orders"][s]["units"] for s in c["ids"])
        for c in d["cases"].values()
        if c is not skip
        and c["wait"] in ("handover", "reserved")
        and c["plan"]["rider"] == r
    )
    return held + reserved


def notify(d, c, wait, *actors):
    c.update(wait=wait, expires=d["now"] + 15)
    for a in actors:
        key = f"{c['id']}.{c['version']}.{wait}"
        d["inbox"].setdefault(a, {}).setdefault(
            key, dict(case=c["id"], purpose=wait, read=False)
        )


def escalate(c, reason):
    c.update(state="ESCALATED", wait="", reason=reason)


def replan(c, reason, exclude=False):
    p = c.get("plan")
    if p:
        if p.get("receipt"):
            return escalate(c, reason)
        p["outcome"] = reason
        c["history"].append(p)
        if exclude:
            c["excluded"].append(p["rider"])
    c.setdefault("timeline", []).append(
        dict(
            action="replan",
            source="System",
            minute=None,
            ok=True,
            code=reason,
            rider=p["rider"] if p else None,
            version=c["version"],
        )
    )
    c.update(state="INVESTIGATING", wait="", reason=reason, seen={}, plan=None)
    if c["version"] >= 3:
        escalate(c, "PLAN_LIMIT " + reason)


def refresh(d):
    for c in d["cases"].values():
        if c["state"] in END:
            continue
        p = c["plan"]
        if c["wait"] and d["now"] >= c["expires"]:
            if c["wait"] == "customer":
                escalate(c, "CUSTOMER_TIMEOUT")
            elif c["wait"] == "proof":
                escalate(c, "VERIFY_FAILED")
            else:
                replan(c, "EXPIRED")
        elif (
            p
            and not p.get("commit")
            and (p["rev"] != d["revision"] or d["now"] >= p["until"])
        ):
            replan(c, "STALE" if p["rev"] != d["revision"] else "EXPIRED")
    for o in d["orders"].values():
        if o["state"] == "RETRY_SCHEDULED" and d["now"] >= o["window"][0]:
            o["state"] = "OUT_FOR_DELIVERY"
