#!/usr/bin/env python3
"""Tests of a render through the C layer (host-interface 7.2), with no window: an address, the request the core asks for,
and the reply the scripted host gives (the test network's reference replies, testnet/data/out).

    viewer/test/test_render.py        (after viewer/build.sh core)"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_core as t  # noqa: E402
from test_core import A, enc, dec, ev, run, check  # noqa: E402
import test_networks as n  # noqa: E402

OUT = os.path.join(HERE, "..", "..", "testnet", "data", "out")


def reply(name):
    return open(os.path.join(OUT, "replies", name + ".etf"), "rb").read()


def case(name):
    return open(os.path.join(OUT, "cases", name + ".etf"), "rb").read()


READY = n.START + n.ADD + n.PASS
ADDR = "tempus://127.0.0.1:24401/"


def go(name, args=""):
    return ev("address", tab=1, text=(ADDR + name + args).encode())


def outcome(req, body, ok=True):
    return ev("outcome", req=req, result=A("ok" if ok else "failed"), body=body if ok else b"")


LOOK = enc(A("look_only"))
DOES = enc(A("does_something"))


def page(name, args=""):
    """the address bar: the mark query (request 1) answered look-only; the page itself is request 2"""
    return [go(name, args), ("wait", 200), outcome(1, LOOK), ("wait", 200)]


def regions(cmds, tab=1):
    """the last items sent for each region of the tab"""
    out = {}
    for c in cmds:
        if c[0] == "region" and c[1]["tab"] == tab:
            out[c[1]["region"].decode()] = c[1]["items"]
        if c[0] == "remove_region" and c[1]["tab"] == tab:
            out.pop(c[1]["region"].decode(), None)
        if c[0] == "render" and c[1]["tab"] == tab:
            out = {}
    return out


def tags(items):
    return [i[0] for i in items]


def main():
    t.build_drive()

    # ---- the first request of a render: the address bar asks the mark query first (requirement 5.11)
    cmds, code, err = run(READY + [go("home"), ("wait", 200)] + n.END)
    q = n.by(cmds, "request")
    check("the address bar asks the mark query first", q == [{"args": [b"home"], "host": b"127.0.0.1", "name": b"tempus_mark", "network": b"bees-test", "port": 24401, "req": 1}], q)
    r = n.by(cmds, "render")
    check("an address starts a render", len(r) == 1 and r[0]["tab"] == 1 and r[0]["network_name"] == b"TEMPUS test network", r)
    if r:
        check("with the canonical address and the host", r[0]["address"] == b"tempus://127.0.0.1:24401/home" and r[0]["host"] == b"127.0.0.1:24401", r[0])
    check("main shows loading", tags(regions(cmds).get("main", [])) == ["loading"], regions(cmds))
    cmds, code, err = run(READY + page("home") + n.END)
    q = n.by(cmds, "request")
    check("a look-only answer sends the page's request", q[1:] == [{"args": [], "host": b"127.0.0.1", "name": b"home", "network": b"bees-test", "port": 24401, "req": 2}], q)
    cmds, code, err = run(READY + [go("home"), ("wait", 200), outcome(1, DOES), ("wait", 200)] + n.END)
    m = regions(cmds).get("main", [])
    check("a does-something answer refuses the address with a note", len(n.by(cmds, "request")) == 1 and tags(m) == ["note"] and b"not opened" in m[0][1]["text"], m)
    cmds, code, err = run(READY + [go("home"), ("wait", 200), outcome(1, b"", ok=False), ("wait", 200)] + n.END)
    check("a failed mark query shows could not be fetched", tags(regions(cmds).get("main", [])) == ["failed"], regions(cmds))
    cmds, code, err = run(READY + page("node", "?a0=n01&a1=x%20y") + n.END)
    q = n.by(cmds, "request")
    check("arguments are the values in order, percent-decoded (requirement 3.8)", len(q) == 2 and q[0]["args"] == [b"node"] and q[1]["args"] == [b"n01", b"x y"], q)

    # ---- replies carried out
    for name in ["home", "nodes", "docs_intro", "search", "directory", "gallery"]:
        body = reply(name)
        cmds, code, err = run(READY + page(name) + [outcome(2, body), ("wait", 300)] + n.END)
        rg = regions(cmds)
        want = dec(body)
        notes = [i for items in rg.values() for i in items if i[0] == "note"]
        fails = [i for items in rg.values() for i in items if i[0] == "failed"]
        check(f"reply {name}: carried out with no note and no failure", rg.get("main") is not None and not notes and not fails, (notes, fails))
        made = [c[1]["name"].decode() for c in want if c[0] == "region"]
        check(f"reply {name}: every region it makes is sent", all(m in rg for m in made), (made, list(rg)))
        titles = [c[1]["text"] for c in want if c[0] == "title"]
        got_titles = [c["text"] for c in n.by(cmds, "title")] if titles else []
        check(f"reply {name}: its title is set", got_titles == titles[-1:], (titles, got_titles))

    # the items of home, in the host's form
    cmds, code, err = run(READY + page("home") + [outcome(2, reply("home")), ("wait", 300)] + n.END)
    rg = regions(cmds)
    want = [c for c in dec(reply("home")) if c[0] not in ("vocabulary", "title", "language", "keep")]
    main_items = rg.get("main", [])
    want_main = [c for c in want if c[1].get("into") == b"main"]
    check("home: main holds one item per command into main, in order", tags(main_items) == [c[0] for c in want_main], (tags(main_items), [c[0] for c in want_main]))
    links = [i for i in main_items if i[0] == "link_block"] + [r for i in main_items if i[0] == "paragraph" for r in i[1]["runs"] if r[0] == "link"]
    check("links carry an item number and their address", links and all("item" in l[1] and l[1]["to"].startswith(b"tempus://") for l in links), links[:2])

    # ---- failures
    cmds, code, err = run(READY + page("home") + [outcome(2, b"", ok=False), ("wait", 200)] + n.END)
    check("a failed request shows could not be fetched with try again", tags(regions(cmds).get("main", [])) == ["failed"] and regions(cmds)["main"][0][1]["retry"] in (True, "true"), regions(cmds))
    cmds, code, err = run(READY + page("home") + [outcome(2, case("newer_version")), ("wait", 200)] + n.END)
    m = regions(cmds).get("main", [])
    check("a newer vocabulary says the page needs a newer viewer", tags(m) == ["note"] and b"newer viewer" in m[0][1]["text"], m)
    cmds, code, err = run(READY + page("home") + [outcome(2, case("unknown_action")), ("wait", 200)] + n.END)
    check("a refused reply shows could not be fetched", tags(regions(cmds).get("main", [])) == ["failed"], regions(cmds))
    cmds, code, err = run(READY + page("home") + [outcome(2, case("image_without_alt")), ("wait", 200)] + n.END)
    notes = [i for i in regions(cmds).get("main", []) if i[0] == "note"]
    check("a refused command leaves a note where it would have gone", len(notes) == 1 and b"could not be shown" in notes[0][1]["text"], notes)
    cmds, code, err = run(READY + page("home") + [outcome(7, reply("home")), ("wait", 200)] + n.END)
    check("an outcome nobody waits for is ignored", tags(regions(cmds).get("main", [])) == ["loading"], regions(cmds))

    # ---- a second address replaces the render
    # home's reply fetches its status region: request 3 is that fetch's mark query, and the new address is request 4
    cmds, code, err = run(READY + page("home") + [outcome(2, reply("home")), ("wait", 200), go("nodes"), ("wait", 200), outcome(4, LOOK), ("wait", 200), outcome(5, reply("nodes")), ("wait", 300)] + n.END)
    names = [q["name"] for q in n.by(cmds, "request")]
    check("a second address gives a second render and request", len(n.by(cmds, "render")) == 2 and names[:5] == [b"tempus_mark", b"home", b"tempus_mark", b"tempus_mark", b"nodes"], names)
    check("leaving a render cancels what it still waits for", n.by(cmds, "cancel") == [{"req": 3}], n.by(cmds, "cancel"))
    check("no actor failed", not n.by(cmds, "report"))
    check("all stopped in order", code == "0", code)

    print("render: %d failures" % t.failures)
    return 1 if t.failures else 0


if __name__ == "__main__":
    sys.exit(main())
