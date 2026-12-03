#!/usr/bin/env python3
"""Tests of acting on a render through the C layer (phase 1 milestone 4), with no window: fetch and the mark query,
links, buttons and forms, history and kept copies, timed refresh, images in parts, links from outside, try again.
The host's answers are scripted; the core numbers its requests 1, 2, 3 ... in the order it sends them.

    viewer/test/test_act.py        (after viewer/build.sh core)"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_core as t  # noqa: E402
from test_core import A, enc, dec, ev, run, check  # noqa: E402
import test_networks as n  # noqa: E402
from test_render import READY, go, outcome, LOOK, DOES, page, reply, case, regions, tags  # noqa: E402

T = A("true")


def requests(cmds):
    return [(q["req"], q["name"].decode(), q["args"]) for q in n.by(cmds, "request")]


def items_of(cmds, tab=1):
    """every item of the tab's current regions, inner run items included"""
    out = []
    for items in regions(cmds, tab).values():
        for i in items:
            out.append(i)
            m = i[1] if isinstance(i[1], dict) else {}
            runs = list(m.get("runs", []))
            if i[0] == "list":
                runs += [r for rs in m.get("items", []) for r in rs]
            out += [("link", r[1]) for r in runs if r[0] == "link"]
    return out


def item_no(cmds, tag, pred=lambda m: True, tab=1):
    for i in items_of(cmds, tab):
        if i[0] == tag and pred(i[1]):
            return i[1]["item"]
    return None


def history(cmds, tab=1):
    h = [c for c in n.by(cmds, "history") if c["tab"] == tab]
    tf = lambda v: v in (True, "true")
    return (tf(h[-1]["back"]), tf(h[-1]["forward"])) if h else None


def cmd(tag, **m):
    return (A(tag), {A(k): v for k, v in m.items()})


def req(name, args=(), into=b""):
    return {A("name"): name, A("args"): list(args), A("into"): into}


def mk(*cmds):
    return enc([cmd("vocabulary", version=1)] + list(cmds))


def ask(tag, **k):
    return [ev(tag, **k), ("wait", 200)]


def main():
    t.build_drive()

    # ---- fetch: the mark query first, then the request tied to its region (vocabulary 5.7, requirement 5.4)
    base = READY + page("home") + [outcome(2, reply("home")), ("wait", 200)]
    cmds, code, err = run(base + n.END)
    check("a fetch asks the mark query of its request first", requests(cmds)[2:] == [(3, "tempus_mark", [b"status"])], requests(cmds))
    check("its region shows loading meanwhile", tags(regions(cmds).get("status", [])) == ["loading"], regions(cmds).get("status"))
    cmds, code, err = run(base + [outcome(3, LOOK), ("wait", 200), outcome(4, reply("status")), ("wait", 200)] + n.END)
    check("a look-only answer sends the fetch's request", requests(cmds)[3:] == [(4, "status", [])], requests(cmds))
    check("and its reply fills the region", tags(regions(cmds).get("status", [])) == ["paragraph"], regions(cmds).get("status"))
    check("home is not kept: it holds a fetch (requirement 12.1)", len(requests(cmds)) == 4, requests(cmds))
    cmds, code, err = run(base + [outcome(3, DOES), ("wait", 200)] + n.END)
    st = regions(cmds).get("status", [])
    check("a does-something answer leaves a note instead", tags(st) == ["note"] and b"not fetched" in st[0][1]["text"] and len(requests(cmds)) == 3, st)
    cmds, code, err = run(base + [outcome(3, LOOK), ("wait", 200), outcome(4, b"", ok=False), ("wait", 200)] + n.END)
    st = regions(cmds).get("status", [])
    check("a failed fetch shows could not be fetched, with try again", tags(st) == ["failed"], st)
    cmds, code, err = run(base + [outcome(3, LOOK), ("wait", 200), outcome(4, b"", ok=False), ("wait", 200)]
                          + ask("retry", tab=1, region=b"status") + [outcome(5, LOOK), ("wait", 200)] + n.END)
    check("try again asks the mark query and the request again (requirement 7.3)", requests(cmds)[4:] == [(5, "tempus_mark", [b"status"]), (6, "status", [])], requests(cmds))

    # ---- links (vocabulary 5.6) and history (requirement 12.3)
    dir_ = READY + page("directory") + [outcome(2, reply("directory")), ("wait", 200)]
    cmds, code, err = run(dir_ + n.END)
    intro = item_no(cmds, "link", lambda m: m["to"].endswith(b"/docs_intro"))
    check("the directory's links carry item numbers", intro is not None, items_of(cmds)[:3])
    seq = dir_ + ask("follow", tab=1, item=intro)
    cmds, code, err = run(seq + n.END)
    check("a link to the same network is asked at once, with no mark query", requests(cmds)[2:] == [(3, "docs_intro", [])], requests(cmds))
    check("and Back is enabled", history(cmds) == (True, False), history(cmds))
    seq += [outcome(3, reply("docs_intro")), ("wait", 200)]
    cmds, code, err = run(seq + n.END)
    check("a reply that states keep asks the mark query before it is kept (12.1)", requests(cmds)[3:] == [(4, "tempus_mark", [b"docs_intro"])], requests(cmds))
    seq += [outcome(4, LOOK), ("wait", 100)] + ask("back", tab=1)
    cmds, code, err = run(seq + n.END)
    check("Back to a page not kept asks the mark query, then the page", requests(cmds)[4:] == [(5, "tempus_mark", [b"directory"])], requests(cmds))
    check("and Forward is enabled", history(cmds) == (False, True), history(cmds))
    seq += [outcome(5, LOOK), ("wait", 200), outcome(6, reply("directory")), ("wait", 200)] + ask("forward", tab=1)
    cmds, code, err = run(seq + n.END)
    r = n.by(cmds, "render")[-1]
    check("Forward to a kept page shows it with no request", requests(cmds)[6:] == [] and r["address"].endswith(b"/docs_intro") and not r["old"] in (True, "true"), (requests(cmds), r))
    check("the kept page is drawn", "heading" in tags(regions(cmds).get("main", [])), regions(cmds).get("main", [])[:2])
    check("Back is enabled again, Forward not", history(cmds) == (True, False), history(cmds))
    cmds, code, err = run(seq + ask("reload", tab=1) + [outcome(7, b"", ok=False), ("wait", 200)] + n.END)
    r = n.by(cmds, "render")[-1]
    check("Reload asks again; when the network cannot be reached the kept copy shows, marked old (12.2)",
          requests(cmds)[6:] == [(7, "tempus_mark", [b"docs_intro"])] and r["old"] in (True, "true") and "heading" in tags(regions(cmds).get("main", [])), (requests(cmds)[6:], r))
    cmds, code, err = run(dir_ + ask("follow", tab=1, item=intro) + ask("back", tab=1) + [outcome(4, DOES), ("wait", 200)] + n.END)
    m = regions(cmds).get("main", [])
    check("Back to a page the network marks does-something shows that it is not asked again", tags(m) == ["note"] and b"result of an action" in m[0][1]["text"], m)
    check("going back cancels the request still waited for", {"req": 3} in n.by(cmds, "cancel"), n.by(cmds, "cancel"))

    # a link to a host of no added network
    other = mk(cmd("link_block", into=b"main", text=b"elsewhere", to=b"tempus://192.0.2.7/home"))
    cmds, code, err = run(READY + page("home") + [outcome(2, other), ("wait", 200)] + n.END)
    el = item_no(cmds, "link_block")
    cmds, code, err = run(READY + page("home") + [outcome(2, other), ("wait", 200)] + ask("follow", tab=1, item=el) + n.END)
    check("a link to no added network gives the notice of requirement 4.1", any("No network you have added" in x for x in n.notices(cmds)) and len(requests(cmds)) == 2, n.notices(cmds))

    # ---- buttons: an action is a new render, never asked again (vocabulary 5.5, requirement 12.3)
    node = READY + page("node", "?a0=n01") + [outcome(2, reply("node")), ("wait", 200)]
    cmds, code, err = run(node + n.END)
    btn = item_no(cmds, "button")
    seq = node + ask("press", tab=1, item=btn)
    cmds, code, err = run(seq + n.END)
    check("a button with no into sends its request at once", requests(cmds)[2:] == [(3, "restart_node", [b"n01"])], requests(cmds))
    r = n.by(cmds, "render")[-1]
    check("as a new render, its address without the arguments", r["address"] == b"tempus://127.0.0.1:24401/restart_node", r["address"])
    seq += [outcome(3, reply("restart_node")), ("wait", 200)] + ask("back", tab=1) + [outcome(4, LOOK), ("wait", 200), outcome(5, reply("node")), ("wait", 200)] + ask("forward", tab=1)
    cmds, code, err = run(seq + n.END)
    m = regions(cmds).get("main", [])
    check("Forward to the action shows a note and asks nothing", requests(cmds)[5:] == [] and tags(m) == ["note"] and b"result of an action" in m[0][1]["text"], (requests(cmds)[5:], m))
    cmds, code, err = run(seq + ask("reload", tab=1) + n.END)
    check("Reload of an action asks nothing either", requests(cmds)[5:] == [], requests(cmds)[5:])

    # a button tied to a region: the latest request wins (vocabulary 7.4)
    tied = mk(cmd("region", into=b"main", name=b"box"), cmd("button", into=b"main", label=b"Fill", request=req(b"status", [b"a"], b"box")))
    base = READY + page("home") + [outcome(2, tied), ("wait", 200)]
    cmds, code, err = run(base + n.END)
    fill = item_no(cmds, "button")
    boxed = mk(cmd("paragraph", into=b"box", runs=[(A("plain"), b"filled")]))
    cmds, code, err = run(base + ask("press", tab=1, item=fill) + ask("press", tab=1, item=fill) + [outcome(3, boxed), outcome(4, boxed), ("wait", 200)] + n.END)
    check("a button with into is asked at once, tied to its region", requests(cmds)[2:] == [(3, "status", [b"a"]), (4, "status", [b"a"])], requests(cmds))
    check("pressing again cancels the earlier request", n.by(cmds, "cancel") == [{"req": 3}], n.by(cmds, "cancel"))
    check("the reply fills the region", tags(regions(cmds).get("box", [])) == ["paragraph"], regions(cmds).get("box"))

    # ---- forms (vocabulary 5.5, requirement 5.6)
    srch = READY + page("search") + [outcome(2, reply("search")), ("wait", 200)]
    cmds, code, err = run(srch + n.END)
    form = [i for i in items_of(cmds) if i[0] == "form"][0][1]
    names = [f[1]["name"] for f in form["fields"]]
    values = [b"blue", b"nodes", b"true"][:len(names)]
    cmds, code, err = run(srch + ask("submit", tab=1, item=form["item"], values=values) + n.END)
    want = [x for nm, v in zip(names, values) for x in (nm, v)]
    check("a form sends its request's arguments, then each field's name and value in order", requests(cmds)[2:] == [(3, "search_results", want)], (requests(cmds)[2:], want))

    # ---- timed refresh (vocabulary 5.7, requirement 9)
    live = READY + page("live") + [outcome(2, reply("live")), ("wait", 200), outcome(3, LOOK), ("wait", 200), outcome(4, reply("clock")), ("wait", 200)]
    cmds, code, err = run(live + [("wait", 5600)] + n.END, timeout=40)
    check("a refresh asks the mark query and its request again after its interval",
          requests(cmds)[4:6] == [(5, "tempus_mark", [b"clock"])], requests(cmds))
    cmds, code, err = run(live + [("wait", 5600), outcome(5, LOOK), ("wait", 200)] + n.END, timeout=40)
    check("then the refresh's own request", requests(cmds)[5:6] == [(6, "clock", [b"1"])], requests(cmds))
    edit = mk(cmd("region", into=b"main", name=b"r"),
              cmd("form", into=b"r", label=b"Go", fields=[(A("text"), {A("name"): b"q", A("label"): b"Q"})], submit=req(b"search_results")),
              cmd("refresh", into=b"r", every_s=5, request=req(b"clock", [b"1"])))
    base = READY + page("home") + [outcome(2, edit), ("wait", 200)]
    cmds, code, err = run(base + n.END)
    f = item_no(cmds, "form")
    cmds, code, err = run(base + ask("edited", tab=1, item=f) + [("wait", 5600)] + n.END, timeout=40)
    check("no refresh while a field inside the region has been edited (9.3)", requests(cmds)[2:] == [], requests(cmds)[2:])

    # ---- images in parts (vocabulary 6, requirement 8)
    gal = READY + page("gallery") + [outcome(2, reply("gallery")), ("wait", 200)]
    cmds, code, err = run(gal + n.END)
    imgs = [i[1] for i in regions(cmds)["main"] if i[0] == "image"]
    check("each image starts loading and asks the mark query of its source", [i["state"] for i in imgs] == ["loading"] * 3 and requests(cmds)[2:] == [(3, "tempus_mark", [b"image_part"]), (4, "tempus_mark", [b"image_part"]), (5, "tempus_mark", [b"image_part"])], (imgs, requests(cmds)))
    cmds, code, err = run(gal + [outcome(3, LOOK), outcome(5, LOOK), ("wait", 200)] + n.END)
    parts = n.by(cmds, "part")
    icon, photo = imgs[0]["image"], imgs[2]["image"]
    check("a small image is one part: its source's arguments, then offset and length",
          parts and parts[0]["args"] == [b"icon", b"0", b"2017"] and parts[0]["image"] == icon and parts[0]["offset"] == 0 and parts[0]["tab"] == 1, parts[:1])
    check("a large image comes in parts of at most 131000 bytes, two at a time",
          [(p["args"], p["offset"]) for p in parts[1:]] == [([b"photo", b"0", b"131000"], 0), ([b"photo", b"131000", b"103174"], 131000)], [(p["args"], p["offset"]) for p in parts[1:]])
    cmds, code, err = run(gal + [outcome(3, LOOK), ("wait", 200), ev("part", req=6, result=A("ok"), length=2017), ("wait", 200)] + n.END)
    states = {i[1]["image"]: i[1]["state"] for i in regions(cmds)["main"] if i[0] == "image"}
    check("when every part has arrived the image is ready", states.get(icon) == "ready", states)
    cmds, code, err = run(gal + [outcome(3, LOOK), ("wait", 200), ev("part", req=6, result=A("ok"), length=100), ("wait", 200)] + n.END)
    states = {i[1]["image"]: i[1]["state"] for i in regions(cmds)["main"] if i[0] == "image"}
    check("a part of the wrong length fails the image and frees its bytes", states.get(icon) == "failed" and {"image": icon, "tab": 1} in n.by(cmds, "drop_image"), (states, n.by(cmds, "drop_image")))
    cmds, code, err = run(gal + [outcome(4, DOES), ("wait", 200)] + n.END)
    states = [i[1]["state"] for i in regions(cmds)["main"] if i[0] == "image"]
    check("an image whose source is not look-only fails", states[1] == "failed", states)
    cmds, code, err = run(READY + page("home") + [outcome(2, case("image_too_large")), ("wait", 200)] + n.END)
    states = [i[1]["state"] for i in regions(cmds)["main"] if i[0] == "image"]
    check("an image over the 5 MB cap shows too large and asks nothing", states == ["too_large"] and len(requests(cmds)) == 2, (states, requests(cmds)))
    cmds, code, err = run(gal + [outcome(3, LOOK), ("wait", 200)] + ask("address", tab=1, text=b"tempus://127.0.0.1:24401/home") + n.END)
    check("leaving the render frees the images' bytes", sorted(d["image"] for d in n.by(cmds, "drop_image")) == sorted(i["image"] for i in imgs), n.by(cmds, "drop_image"))

    # ---- links from outside (requirements 5.3, 5.11)
    cmds, code, err = run(READY + ask("outside_link", text=b"tempus://127.0.0.1:24401/restart_node?a0=n01") + n.END)
    check("a link from outside asks for a new tab", n.by(cmds, "open_tab") == [{"ref": 1, "window": 0}], n.by(cmds, "open_tab"))
    out = READY + ask("outside_link", text=b"tempus://127.0.0.1:24401/restart_node?a0=n01") + [ev("tab_opened", window=2, tab=2, ref=1), ("wait", 200)]
    cmds, code, err = run(out + [outcome(1, DOES), ("wait", 200)] + n.END)
    m = regions(cmds, 2).get("main", [])
    check("in that tab the mark query comes first, and a does-something name is refused",
          requests(cmds) == [(1, "tempus_mark", [b"restart_node"])] and tags(m) == ["note"] and b"not opened" in m[0][1]["text"], (requests(cmds), m))

    # ---- the shell's acts (milestone 5): stop, links in a new tab, reopen, what render tells the host
    cmds, code, err = run(READY + page("home") + [outcome(2, reply("home")), ("wait", 200)] + n.END)
    r = n.by(cmds, "render")[-1]
    check("render names the network and says whether the page came from an action", r["network"] == b"bees-test" and r["action"] in (False, "false"), r)
    check("the page's language goes to the host", n.by(cmds, "language") == [{"tab": 1, "text": b"en"}], n.by(cmds, "language"))
    cmds, code, err = run(node + ask("press", tab=1, item=btn) + n.END)
    check("a render from an action says so", n.by(cmds, "render")[-1]["action"] in (True, "true"), n.by(cmds, "render")[-1])
    cmds, code, err = run(READY + page("home") + [outcome(2, reply("home")), ("wait", 200)] + ask("stop", tab=1) + n.END)
    st = regions(cmds).get("status", [])
    check("Stop cancels what the tab waits for, and its region shows try again", n.by(cmds, "cancel") == [{"req": 3}] and tags(st) == ["failed"], (n.by(cmds, "cancel"), st))
    cmds, code, err = run(gal + [outcome(3, LOOK), ("wait", 200)] + ask("stop", tab=1) + n.END)
    states = [i[1]["state"] for i in regions(cmds)["main"] if i[0] == "image"]
    check("Stop fails images still loading", states == ["failed"] * 3 and len(n.by(cmds, "part")) == 1, (states, len(n.by(cmds, "part"))))
    cmds, code, err = run(dir_ + ask("follow_new", tab=1, item=intro, window=False) + [ev("tab_opened", window=2, tab=2, ref=1), ("wait", 200)] + n.END)
    check("a link opened in a new tab asks for a tab", n.by(cmds, "open_tab") == [{"ref": 1, "window": 0}], n.by(cmds, "open_tab"))
    check("and, on the same network, is asked there at once", requests(cmds)[2:] == [(3, "docs_intro", [])] and n.by(cmds, "render")[-1]["tab"] == 2, requests(cmds))
    cmds, code, err = run(dir_ + ask("follow_new", tab=1, item=intro, window=True) + n.END)
    check("or in a new window", n.by(cmds, "open_window") == [{"ref": 1}], n.by(cmds, "open_window"))
    cmds, code, err = run(READY + ask("reopen", text=b"tempus://127.0.0.1:24401/restart_node", action=True) + [ev("tab_opened", window=2, tab=2, ref=1), ("wait", 200)] + n.END)
    m = regions(cmds, 2).get("main", [])
    check("a reopened action is not asked again (12.3)", requests(cmds) == [] and tags(m) == ["note"] and b"result of an action" in m[0][1]["text"], (requests(cmds), m))
    cmds, code, err = run(READY + ask("reopen", text=b"tempus://127.0.0.1:24401/home", action=False) + [ev("tab_opened", window=2, tab=2, ref=1), ("wait", 200)] + n.END)
    check("a reopened page asks the mark query first", requests(cmds) == [(1, "tempus_mark", [b"home"])], requests(cmds))

    # ---- closing a tab
    cmds, code, err = run(gal + [outcome(3, LOOK), ("wait", 200), ev("tab_closed", tab=1), ("wait", 200)] + n.END)
    check("closing a tab cancels its requests and frees its images", len(n.by(cmds, "drop_image")) == 3 and n.by(cmds, "cancel"), (n.by(cmds, "drop_image"), n.by(cmds, "cancel")))
    check("no actor failed", not n.by(cmds, "report"))
    check("all stopped in order", code == "0", code)

    print("act: %d failures" % t.failures)
    return 1 if t.failures else 0


if __name__ == "__main__":
    sys.exit(main())
