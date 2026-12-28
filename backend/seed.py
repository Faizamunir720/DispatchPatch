from pathlib import Path
import re


def minutes(t):
    h, m = map(int, t.split(":"))
    return 60 * h + m


def base():
    orders = {}
    for row in Path(__file__).with_name("orders.psv").read_text().splitlines()[1:]:
        name, area, cod, window, status = row.split("|")
        sid = name[:4]
        rid, holder = status[-len(status.split("/")[-1]) - 4 :].split("/")
        node, x, y = re.search(r"(N\d+) \((\d),(\d)\)", area).groups()
        done = holder == "NONE"
        orders[sid] = dict(
            customer=name[4:7],
            name=name[8:],
            area=area.split(node)[0],
            node=node,
            xy=[int(x), int(y)],
            units=1,
            cod=int(cod.replace(",", "")),
            payment="PENDING" if cod != "0" else "NOT_REQUIRED",
            window=list(map(minutes, window.split("–"))),
            state="DELIVERED"
            if done
            else "READY"
            if holder == "HUB"
            else "OUT_FOR_DELIVERY",
            rider=rid,
            holder=holder,
            attempts=int(done),
            proof="P-S003" if done else "",
            time=720 if done else None,
            manifest=1,
        )
    fleet = {
        r: dict(name=n, node=node, capacity=k, available=True)
        for r, n, node, k in [
            ("R01", "Adeel Noor", "N01", 4),
            ("R02", "Bilal Rehan", "N05", 5),
            ("R03", "Sara Javed", "N08", 7),
            ("R04", "Haris Sami", "N12", 8),
        ]
    }
    return dict(
        company="DispatchPatch Courier",
        branch="B01 · Rawalpindi",
        now=720,
        revision=1,
        orders=orders,
        fleet=fleet,
        cases={},
        inbox={},
        policy=dict(
            service=[600, 1140],
            attempts=3,
            expiry=15,
            meeting="HUB",
            address="immutable",
            cod="simulation only",
        ),
    )
