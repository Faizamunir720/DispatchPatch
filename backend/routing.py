from ortools.constraint_solver import pywrapcp, routing_enums_pb2
from .policy import load, require


def travel(a, b):
    return 0 if a == b else 5 + 3 * sum(abs(x - y) for x, y in zip(a, b))


def jobs(d, c, r):
    return {s: o for s, o in d["orders"].items() if s in c["ids"] or o["holder"] == r}


def interval(c, s, o):
    return c.get("window") or o["window"] if s in c["ids"] else o["window"]


def start(d, c, r):
    node = d["fleet"][r]["node"]
    xy = next((o["xy"] for o in d["orders"].values() if o["node"] == node), [0, 0])
    if c["transfer"]:
        return [0, 0], d["now"] + travel(xy, [0, 0])
    return xy, d["now"]


def check(capacity, units, available, window, eta):
    require(available, "RIDER_UNAVAILABLE")
    require(units <= capacity, "CAPACITY")
    require(window[0] <= eta <= min(window[1], 1135), "TIME_WINDOW")


def validate(d, c, p):
    r = p["rider"]
    f = d["fleet"][r]
    group = jobs(d, c, r)
    require(
        all(
            d["orders"][s]["holder"] == c["sender"]
            and d["orders"][s]["rider"] == c["sender"]
            for s in c["ids"]
        ),
        "CUSTODY",
    )
    require(
        r not in c["excluded"] and (c["transfer"] or r == c["sender"]), "INELIGIBLE"
    )
    if p["kind"] == "return":
        return
    require(set(p["route"]) == set(group), "MISSING_JOB")
    xy, t = start(d, c, r)
    for s, eta in p["route"].items():
        o = group[s]
        check(f["capacity"], p["units"], f["available"], interval(c, s, o), eta)
        require(eta >= t + travel(xy, o["xy"]), "UNREACHABLE")
        xy, t = o["xy"], eta + 5
    require(
        p["units"]
        == load(d, r, c)
        + sum(
            d["orders"][s]["units"] for s in c["ids"] if d["orders"][s]["holder"] != r
        ),
        "LOAD_CHANGED",
    )


def solve(d, c, early=False, only=None, priority=False):
    for r, f in d["fleet"].items():
        if only and r != only:
            continue
        if r in c["excluded"] or (not c["transfer"] and r != c["sender"]):
            continue
        if c.get("returning"):
            return dict(kind="return", rider=r, route={}, units=load(d, r))
        extra = sum(d["orders"][s]["units"] for s in c["ids"]) if c["transfer"] else 0
        units = load(d, r, c) + extra
        if (
            not f["available"]
            or units > f["capacity"]
            or (c["transfer"] and r == c["sender"])
        ):
            continue
        group = jobs(d, c, r)
        keys = list(group)
        xy, t = start(d, c, r)
        coords = [xy] + [o["xy"] for o in group.values()]
        if t > 1135 or any(interval(c, s, o)[0] > 1135 for s, o in group.items()):
            continue
        m = pywrapcp.RoutingIndexManager(len(coords), 1, 0)
        model = pywrapcp.RoutingModel(m)

        def cost(i, j):
            a, b = m.IndexToNode(i), m.IndexToNode(j)
            return (5 if a else 0) + (travel(coords[a], coords[b]) if b else 0)

        callback = model.RegisterTransitCallback(cost)
        model.SetArcCostEvaluatorOfAllVehicles(callback)
        model.AddDimension(callback, 540, 1140, False, "Time")
        dim = model.GetDimensionOrDie("Time")
        dim.CumulVar(model.Start(0)).SetValue(t)
        if early:
            dim.SetGlobalSpanCostCoefficient(2)
        for i, (s, o) in enumerate(group.items(), 1):
            lo, hi = interval(c, s, o)
            dim.CumulVar(m.NodeToIndex(i)).SetRange(lo, min(hi, 1135))
            if priority and s in c["ids"]:
                dim.SetCumulVarSoftUpperBound(m.NodeToIndex(i), lo, 5)
        params = pywrapcp.DefaultRoutingSearchParameters()
        params.first_solution_strategy = (
            routing_enums_pb2.FirstSolutionStrategy.PATH_CHEAPEST_ARC
        )
        params.time_limit.FromMilliseconds(300)
        sol = model.SolveWithParameters(params)
        if not sol:
            if model.status() != 6:
                return {"error": "SOLVER_TIMEOUT_OR_UNKNOWN"}
            continue
        route = {}
        i = sol.Value(model.NextVar(model.Start(0)))
        while not model.IsEnd(i):
            route[keys[m.IndexToNode(i) - 1]] = sol.Min(dim.CumulVar(i))
            i = sol.Value(model.NextVar(i))
        return dict(
            kind="transfer" if c["transfer"] else "retry",
            rider=r,
            units=units,
            capacity=f["capacity"],
            route=route,
            minutes=sum(
                travel(a, b)
                for a, b in zip(
                    [xy] + [group[s]["xy"] for s in route],
                    [group[s]["xy"] for s in route],
                )
            ),
            objective="early finish" if early else "priority" if priority else "travel",
        )
    return {"error": "NO_FEASIBLE_ROUTE"}
