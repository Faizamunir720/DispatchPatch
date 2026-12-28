import re
from .policy import END, load, permit, require, replan, refresh


def incident(d, a, q):
    why = q.reason
    require(why and why not in ("CAPACITY", "DECLINED"), "REASON_REQUIRED", 422)
    transfer = why in ("RIDER_UNAVAILABLE", "HANDOVER_REQUIRED")
    if transfer:
        r = q.target
        permit(r in d["fleet"] and a in ("SUP", r))
        require(d["fleet"][r]["available"])
        ids = [s for s, o in d["orders"].items() if o["holder"] == r]
        require(ids, "NO_PARCELS")
        if why == "RIDER_UNAVAILABLE":
            d["fleet"][r]["available"] = False
    else:
        o = d["orders"].get(q.target)
        require(o, "UNKNOWN_SHIPMENT", 404)
        r = o["rider"]
        permit(a in ("SUP", r) or (a == o["customer"] and why == "RESCHEDULE"))
        require(o["state"] == "OUT_FOR_DELIVERY" and o["holder"] == r, "NOT_IN_TRANSIT")
        ids = [q.target]
        o.update(state="FAILED_ATTEMPT", attempts=o["attempts"] + 1)
        if why in ("COD_UNPAID", "REFUSED") and o["cod"]:
            o["payment"] = "REFUSED_SIM"
    require(
        not any(
            set(ids) & set(c["ids"])
            for c in d["cases"].values()
            if c["state"] not in END
        ),
        "ACTIVE_CASE",
    )
    d["revision"] += 1
    d["cases"][q.key] = dict(
        id=q.key,
        event=why,
        sender=r,
        ids=ids,
        transfer=transfer,
        state="OPEN",
        version=0,
        plan=None,
        history=[],
        excluded=[],
        seen={},
        wait="",
        reason="",
        created=d["now"],
        actor=a,
        returning=why in ("INCORRECT_ADDRESS", "REFUSED", "COD_UNPAID")
        or any(d["orders"][s]["attempts"] >= 3 for s in ids),
    )


def shipment(d, a, q):
    s = q.target
    action = q.action
    if action == "create":
        permit(a == "SUP")
        require(s not in d["orders"], "DUPLICATE")
        require(
            re.fullmatch("S[0-9]{3}", s)
            and q.customer in [f"C{i:02}" for i in range(1, 17)]
            and q.rider in d["fleet"]
            and q.start < q.end,
            "CHECK_ID_CUSTOMER_RIDER_WINDOW",
            422,
        )
        xy = next(
            (o["xy"] for o in d["orders"].values() if o["node"] == q.node),
            [5, 5] if q.node == "N16" else None,
        )
        require(xy, "INVALID_NODE", 422)
        d["orders"][s] = dict(
            customer=q.customer,
            name=q.customer,
            area="Sample sector",
            node=q.node,
            xy=xy,
            units=q.units,
            cod=q.cod,
            payment="PENDING" if q.cod else "NOT_REQUIRED",
            window=[q.start, q.end],
            state="READY",
            rider=q.rider,
            holder="HUB",
            attempts=0,
            proof="",
            manifest=1,
        )
    else:
        o = d["orders"].get(s)
        require(o, "NOT_FOUND", 404)
        permit(o["rider"] == a)
        f = d["fleet"][a]
        require(f["available"] or action == "return", "UNAVAILABLE")
        if action == "collect":
            require(
                o["state"] == "READY" and o["holder"] == "HUB" and f["node"] == "HUB",
                "HUB_REQUIRED",
            )
            require(load(d, a) + o["units"] <= f["capacity"], "CAPACITY")
            o.update(holder=a, state="OUT_FOR_DELIVERY", collection="COL-" + s)
        else:
            cases = [
                c
                for c in d["cases"].values()
                if s in c["ids"] and c["state"] not in END
            ]
            require(all(c["state"] == "VERIFYING" for c in cases), "RECOVERY_PENDING")
            require(o["holder"] == a, "CUSTODY")
            if action == "return":
                require(
                    cases
                    and o["state"] == "RETURN_PENDING"
                    and f["node"] == "HUB"
                    and q.proof == "RET-" + s,
                    "RETURN_RECEIPT_REQUIRED",
                )
                o.update(state="RETURNED")
            else:
                require(
                    o["state"] == "OUT_FOR_DELIVERY"
                    and q.proof == "P-" + s
                    and (not o["cod"] or q.collected),
                    "PROOF_OR_COD_REQUIRED",
                )
                require(o["window"][0] <= d["now"] <= o["window"][1], "TIME_WINDOW")
                o.update(
                    state="DELIVERED",
                    attempts=o["attempts"] + 1,
                    payment="COLLECTED_SIM" if o["cod"] else "NOT_REQUIRED",
                )
            o.update(holder="NONE", proof=q.proof, time=d["now"])
            for c in cases:
                c["wait"] = ""
    d["revision"] += 1


def execute(d, a, q):
    k = q.action
    t = q.target
    if k == "incident":
        incident(d, a, q)
    elif k == "read":
        permit(t in d["inbox"].get(a, {}))
        d["inbox"][a][t]["read"] = True
    elif k == "advance":
        permit(a == "SUP")
        require(d["now"] + q.minutes <= 1200, "END_OF_DAY")
        d["now"] += q.minutes
    elif k == "arrive":
        permit(a in d["fleet"] and a == t)
        d["fleet"][a]["node"] = "HUB"
        d["revision"] += 1
    elif k in ("create", "collect", "deliver", "return"):
        shipment(d, a, q)
    else:
        c = d["cases"].get(t)
        require(c, "NOT_FOUND", 404)
        p = c["plan"]
        w = c["wait"]
        if k in ("approve", "deny", "resume"):
            permit(a == "SUP")
        elif k in ("confirm", "refuse"):
            permit(not c["transfer"] and a == d["orders"][c["ids"][0]]["customer"])
        else:
            permit(p and (a == p["rider"] or (k == "handover" and a == c["sender"])))
        require(c["state"] not in END and q.version == c["version"], "STALE_VERSION")
        if k == "resume":
            require(c.get("blocked"))
            c.update(blocked="", errors=0)
        elif k in ("confirm", "refuse"):
            require(w == "customer" and q.start < q.end, "INVALID_REQUEST_OR_WINDOW")
            c.update(
                wait="",
                returning=k == "refuse",
                response=k,
                window=[q.start, q.end] if k == "confirm" else None,
            )
        else:
            require(p and p["until"] > d["now"] and p["rev"] == d["revision"], "STALE")
            if k in ("approve", "deny"):
                require(w == "approval")
                if k == "deny":
                    replan(c, "DENIED", True)
                else:
                    p.update(approved=d["now"], by=a)
                    c.update(wait="", state="EXECUTING")
            elif k in ("accept", "reject"):
                require(w == "rider")
                if k == "reject":
                    require(q.reason in ("CAPACITY", "DECLINED"), "REASON_REQUIRED")
                    if q.reason == "CAPACITY" and a == "R03" and load(d, a) <= 6:
                        d["fleet"][a]["capacity"] = 6
                        d["revision"] += 1
                    replan(c, "REJECTED " + q.reason, True)
                else:
                    p.update(accepted=a)
                    c.update(wait="")
                    if c["transfer"]:
                        require(
                            load(d, a) + sum(d["orders"][s]["units"] for s in c["ids"])
                            <= d["fleet"][a]["capacity"],
                            "CAPACITY",
                        )
                        c["wait"] = "reserved"
                        c["expires"] = p["until"]
            else:
                require(
                    w == "handover"
                    and q.node == "HUB"
                    and q.parcels == c["ids"]
                    and a not in p["acks"],
                    "INVALID_HANDOVER",
                )
                d["fleet"][a]["node"] = "HUB"
                p["acks"][a] = q.parcels
                if len(p["acks"]) == 2:
                    c["wait"] = "reserved"
    refresh(d)
