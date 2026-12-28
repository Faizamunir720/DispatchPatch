from .policy import END, escalate, notify, permit, require, load
from .routing import validate
from .strategy import alternatives, render_explanation
from .schemas import Call, Result

READS = [
    "read_fleet",
    "read_shipment",
    "read_company_policies",
    "identify_impacted_orders",
    "check_rider_availability",
]


def choices(c):
    if c["state"] in END or c["wait"] not in ("", "reserved") or c.get("blocked"):
        return []
    if c["state"] == "VERIFYING":
        return ["verify_resolution"]
    p = c["plan"]
    if p:
        if not p.get("approved"):
            return []
        if not p.get("accepted"):
            return ["request_rider_acknowledgment"]
        if c["transfer"] and not p.get("receipt"):
            return [
                "confirm_parcel_handover"
                if p.get("acks")
                else "initiate_parcel_handover"
            ]
        return ["commit_assignment"]
    seen = c["seen"]
    todo = [x for x in READS if x not in seen]
    if todo:
        options = []
        if "read_fleet" in todo:
            options.append("inspect_resources")
        if "read_shipment" in todo:
            options.append("inspect_custody")
        if "read_company_policies" in todo:
            options.append("read_company_policies")
        return options
    if not c["transfer"] and not c["returning"] and not c.get("response"):
        return ["request_customer_confirmation"]
    if "candidate" not in seen and seen.get("options"):
        return list(seen["options"])
    if "candidate" not in seen:
        return (
            ["solve_remaining_routes", "solve_early_finish", "solve_priority"]
            if not c["returning"]
            else ["plan_return"]
        )
    if "error" in seen["candidate"]:
        return ["escalate_exception"]
    if not seen.get("valid"):
        return ["check_candidate_feasibility"]
    return ["request_supervisor_approval"]


def verify(d, c):
    p = c["plan"]
    r = p["rider"]
    if not (
        p.get("by") == "SUP"
        and p["version"] == c["version"]
        and p.get("accepted") == r
        and p.get("approved", 9999) <= p.get("commit", 9999) < p["until"]
        and p.get("validated")
    ):
        return False
    if c["transfer"] and (
        not p.get("receipt") or p.get("acks") != {x: c["ids"] for x in (c["sender"], r)}
    ):
        return False
    for s in c["ids"]:
        o = d["orders"][s]
        if (
            o["holder"] != "NONE"
            or o["rider"] != r
            or o["manifest"] != p["manifest"][s]
        ):
            return False
        if p["kind"] == "return":
            if o["state"] != "RETURNED" or o["proof"] != "RET-" + s:
                return False
        elif (
            o["state"] != "DELIVERED"
            or o["proof"] != "P-" + s
            or not o["window"][0] <= o["time"] <= o["window"][1]
            or (o["cod"] and o["payment"] != "COLLECTED_SIM")
        ):
            return False
    return True


def invoke(d, c, raw, actor):
    permit(actor == "AGENT")
    q = Call.model_validate(raw)
    require(q.case == c["id"] and q.version == c["version"], "STALE_TOOL")
    k = q.tool
    require(k in choices(c), "INVALID_TOOL")
    if c["state"] == "OPEN":
        c["state"] = "INVESTIGATING"
    seen = c["seen"]
    ids = c["ids"]
    sender = c["sender"]
    p = c["plan"]
    orders = {s: d["orders"][s] for s in ids}
    result = {}
    if k in ("inspect_resources", "inspect_custody"):
        reads = (
            ["read_fleet", "check_rider_availability"]
            if k == "inspect_resources"
            else ["read_shipment", "identify_impacted_orders"]
        )
    else:
        reads = [k] if k in READS else []
    if reads:
        for key in reads:
            value = {
                "read_fleet": d["fleet"],
                "read_shipment": orders,
                "read_company_policies": d["policy"],
                "identify_impacted_orders": {s: o["holder"] for s, o in orders.items()},
                "check_rider_availability": {
                    r: f["capacity"] - load(d, r)
                    for r, f in d["fleet"].items()
                    if f["available"] and r not in c["excluded"]
                },
            }[key]
            result[key] = seen[key] = value
    elif k == "request_customer_confirmation":
        notify(d, c, "customer", next(iter(orders.values()))["customer"])
    elif k in (
        "solve_remaining_routes",
        "solve_early_finish",
        "solve_priority",
        "plan_return",
    ):
        first = {
            "solve_priority": "priority",
            "solve_early_finish": "early finish",
        }.get(k, "travel")
        options, error = alternatives(d, c, first)
        seen.update(options=options, rev=d["revision"])
        result = {
            "count": len(options),
            "riders": sorted({p["rider"] for p in options.values()}),
        }
        if not options:
            seen["candidate"] = {"error": error}
            result["error"] = error
    elif k.startswith("recommend_"):
        require(seen["rev"] == d["revision"], "STALE")
        selected = seen["options"][k]
        validate(d, c, selected)
        seen["candidate"] = dict(
            selected,
            selection=k,
            options=seen["options"],
            explanation=render_explanation(q.why, selected),
        )
        result = {
            "selected": k,
            "rider": selected["rider"],
            "why": seen["candidate"]["explanation"],
        }
    elif k == "escalate_exception":
        escalate(c, seen["candidate"]["error"])
    elif k in ("check_candidate_feasibility", "request_supervisor_approval"):
        candidate = seen["candidate"]
        require(seen["rev"] == d["revision"], "STALE")
        validate(d, c, candidate)
        seen["valid"] = True
        if k == "request_supervisor_approval":
            c["version"] += 1
            c.update(
                state="AWAITING_APPROVAL",
                plan=dict(
                    **candidate,
                    version=c["version"],
                    until=d["now"] + 15,
                    rev=d["revision"],
                    window=c.get("window"),
                ),
            )
            notify(d, c, "approval", "SUP")
    elif k == "verify_resolution":
        if verify(d, c):
            c.update(state="RESOLVED", reason="VERIFIED", wait="")
        elif d["now"] >= c["deadline"]:
            escalate(c, "VERIFY_FAILED")
        else:
            c.update(wait="proof", expires=c["deadline"])
        result = {"proofs": {s: o["proof"] for s, o in orders.items()}}
    else:
        r = p["rider"]
        require(
            p["version"] == c["version"]
            and p.get("by") == "SUP"
            and p.get("approved")
            and p["until"] > d["now"]
            and p["rev"] == d["revision"],
            "APPROVAL_REQUIRED",
        )
        if k == "request_rider_acknowledgment":
            notify(d, c, "rider", r)
        else:
            require(p.get("accepted") == r, "CONSENT_REQUIRED")
            if k == "initiate_parcel_handover":
                p["acks"] = {}
                notify(d, c, "handover", sender, r)
            elif k == "confirm_parcel_handover":
                require(p["acks"] == {sender: ids, r: ids}, "DUAL_RECEIPT_REQUIRED")
                validate(d, c, p)
                p["receipt"] = "H" + str(c["version"])
                result = {"receipt": p["receipt"], "parcels": ids}
            elif k == "commit_assignment":
                require(
                    not c["transfer"]
                    or (p.get("receipt") and p["acks"] == {sender: ids, r: ids}),
                    "MISSING_RECEIPT",
                )
                validate(d, c, p)
                for s, o in orders.items():
                    if c["transfer"]:
                        o.update(holder=r, rider=r, manifest=o["manifest"] + 1)
                    elif p["kind"] == "retry":
                        o.update(window=c["window"], state="RETRY_SCHEDULED")
                    else:
                        o.update(state="RETURN_PENDING")
                p.update(
                    commit=d["now"],
                    manifest={s: o["manifest"] for s, o in orders.items()},
                    validated=True,
                )
                d["revision"] += 1
                c.update(
                    wait="",
                    state="VERIFYING",
                    deadline=max([d["now"]] + [p["route"].get(s, 0) for s in ids]) + 15,
                )
                result = {"manifest": p["manifest"]}
    return Result(ok=True, code=c["state"], data=result)
