#!/usr/bin/env python3
"""Flow tests of the whole viewer against the live test network (phase 1 milestone 5, requirement 14): the built app is
run with its development hooks (VIEWER_STEPS, ending each scenario with a dump of what the host holds), in a state kept
apart from the person's (VIEWER_STATE_DIR, and VIEWER_TEST_KEYS so no Keychain is touched).

Starts the test network if it is not running (and stops it again afterwards). Needs viewer/build.sh, testnet/build.sh
and tools/test-pass/build.sh to have run.

    viewer/test/test_flows.py          (about three minutes)"""
import json, os, shutil, socket, subprocess, sys, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__))
VIEWER = os.path.dirname(HERE)
ROOT = os.path.dirname(VIEWER)
TESTNET = os.path.join(ROOT, "testnet")
APP = os.path.join(VIEWER, "build", "TEMPUS Viewer.app", "Contents", "MacOS", "TempusViewer")
TEST_PASS = os.path.join(ROOT, "tools", "test-pass", ".build", "release", "test-pass")
BRIDGE = "tempus://127.0.0.1:24401/"
failures = 0


def check(what, ok, detail=""):
    global failures
    print(f"{'PASS' if ok else 'FAIL'}  {what}" + (f"   ({detail})" if not ok and detail else ""))
    if not ok:
        failures += 1


def bridge_up():
    try:
        socket.create_connection(("127.0.0.1", 24401), timeout=1).close()
        return True
    except OSError:
        return False


class Viewer:
    def __init__(self, base):
        self.base = base
        self.env = dict(os.environ, VIEWER_STATE_DIR=os.path.join(base, "state"), VIEWER_TEST_KEYS=os.path.join(base, "keys"))
        os.makedirs(self.env["VIEWER_STATE_DIR"])
        os.makedirs(self.env["VIEWER_TEST_KEYS"])
        self.n = 0

    def run(self, quit_after, **hooks):
        env = dict(self.env, VIEWER_QUIT_AFTER=str(quit_after), **{"VIEWER_" + k.upper(): v for k, v in hooks.items()})
        p = subprocess.run([APP], env=env, capture_output=True, text=True, timeout=quit_after + 30)
        return p.returncode, p.stderr

    def flow(self, steps, end):
        """steps: [(seconds, act)]; a dump is taken at `end`, and the app quits a second later"""
        self.n += 1
        out = os.path.join(self.base, f"dump{self.n}.json")
        text = ";".join(f"{t}:{a}" for t, a in steps + [(end, "dump=" + out)])
        code, err = self.run(end + 1.5, steps=text)
        try:
            d = json.load(open(out))
        except (OSError, ValueError):
            print(err[-2000:])
            d = {"tabs": [], "networks": []}
        d["code"] = code
        return d


def tab(d, k=0):
    return d["tabs"][k] if len(d["tabs"]) > k else {"regions": {}, "address": "", "title": ""}


def tags(d, region="main", k=0):
    return [i[0] for i in tab(d, k)["regions"].get(region, [])]


def texts(d, region="main", k=0):
    return " ".join(i[1] for i in tab(d, k)["regions"].get(region, []))


def main():
    for f in (APP, TEST_PASS):
        if not os.path.exists(f):
            sys.exit(f"missing {f}: build it first")
    started = False
    if not bridge_up():
        subprocess.run([os.path.join(TESTNET, "network.sh"), "start"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL, start_new_session=True, timeout=120)
        started = True
        for _ in range(60):
            if bridge_up():
                break
            time.sleep(1)
    check("the test network is up", bridge_up())
    base = tempfile.mkdtemp(prefix="viewer-flows-")
    try:
        flows(base)
    finally:
        if started:
            subprocess.run([os.path.join(TESTNET, "network.sh"), "stop"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.rmtree(base, ignore_errors=True)
    print("flows: %d failures" % failures)
    return 1 if failures else 0


def flows(base):
    v = Viewer(base)

    # ---- adding the network: the network file, the key exported, a TEST pass made for it and imported (7.4)
    netfile = os.path.join(base, "bees-test.tempusnet")
    subprocess.check_call([sys.executable, os.path.join(TESTNET, "nodes", "network_file.py"), netfile],
                          env=dict(os.environ, BEES_ROOT=os.path.join(TESTNET, ".deps", "project-bees")), stdout=subprocess.DEVNULL)
    v.run(5, **{"import": netfile, "yes": "1", "save_dir": base, "export": "bees-test"})
    check("the viewer made a key and exported it", os.path.exists(os.path.join(base, "bees-test.tempuskey")))
    subprocess.check_call([TEST_PASS, os.path.join(base, "bees-test.tempuskey")], stdout=subprocess.DEVNULL)
    v.run(4, **{"import": os.path.join(base, "bees-test.tempuspass")})
    d = v.flow([], 2)
    check("the network has a pass", d["networks"] == [{"id": "bees-test", "state": "ok"}], d["networks"])

    # ---- a page and its fetch (5.11, 7)
    d = v.flow([(1, "go=" + BRIDGE + "home")], 5)
    t = tab(d)
    check("home renders, with its title, language and network", t["title"] == "Test network" and t["language"] == "en"
          and t["network_name"] == "TEMPUS test network" and t["host"] == "127.0.0.1:24401", {k: t.get(k) for k in ("title", "language", "network_name", "host")})
    check("its region is filled by the fetch", tags(d, "status") == ["paragraph"], tab(d)["regions"].get("status"))
    check("the app quits in order", d["code"] == 0, d["code"])

    # ---- links, Back, Forward and a kept page (12.1, 12.3)
    steps = [(1, "go=" + BRIDGE + "directory"), (3.5, "follow=8"), (6, "back"), (8.5, "forward")]
    d = v.flow(steps[:2], 5.5)
    check("a link opens its page in the tab", tab(d)["address"] == BRIDGE + "docs_intro" and tab(d)["back"] is True, tab(d)["address"])
    d = v.flow(steps[:3], 8)
    check("Back shows the page before", tab(d)["address"] == BRIDGE + "directory" and tab(d)["forward"] is True and tags(d) == ["heading", "list"], (tab(d)["address"], tags(d)))
    d = v.flow(steps, 10)
    check("Forward shows the kept page", tab(d)["address"] == BRIDGE + "docs_intro" and tags(d)[:1] == ["heading"] and not tab(d)["old"], (tab(d)["address"], tags(d)[:2]))

    # ---- images in parts (8)
    d = v.flow([(1, "go=" + BRIDGE + "gallery")], 7)
    check("every image of the gallery arrives in parts and is ready", [x for x in tags(d) if x.startswith("image")] == ["image:ready"] * 3, tags(d))

    # ---- a form (5.6) and a button (an action, 12.3)
    d = v.flow([(1, "go=" + BRIDGE + "search"), (4, "submit=1|blue|nodes|true")], 7)
    check("a form's reply is a new render", tab(d)["address"] == BRIDGE + "search_results" and "Matches" in texts(d), (tab(d)["address"], texts(d)[:80]))
    d = v.flow([(1, "go=" + BRIDGE + "node?a0=n01"), (4, "press=1")], 7)
    check("a button's reply is a render from an action", tab(d)["address"] == BRIDGE + "restart_node" and tab(d)["action"] is True, (tab(d)["address"], tab(d)["action"]))
    d = v.flow([(1, "go=" + BRIDGE + "node?a0=n01"), (4, "press=1"), (7, "back"), (10, "forward")], 12)
    check("Forward to the action asks nothing and says so", "result of an action" in texts(d), texts(d)[:120])

    # ---- failures, Stop (7.3)
    d = v.flow([(1, "go=" + BRIDGE + "fail")], 5)
    check("a function that fails shows could not be fetched", tags(d) == ["failed"], tags(d))
    d = v.flow([(1, "go=" + BRIDGE + "slow"), (1.8, "stop")], 4)
    check("Stop leaves the waiting page with try again", tags(d) == ["failed"], tags(d))

    # ---- the shell: find, details, a link in a new tab, a link from outside (13, menus-v1)
    d = v.flow([(1, "go=" + BRIDGE + "docs_intro"), (4, "find=viewer"), (4.5, "find_next"), (5, "details"), (5.2, "bigger")], 6)
    t = tab(d)
    check("find marks the items that hold the words, and Find Next moves on", len(t["matches"]) >= 2 and t["find_index"] == 1, (t["matches"], t["find_index"]))
    check("the details panel and text size are per tab", t["details"] is True and t["zoom"] == 1)
    d = v.flow([(1, "go=" + BRIDGE + "directory"), (4, "follow_new=8")], 8)
    check("a link opened in a new tab shows there, the first tab unchanged",
          len(d["tabs"]) == 2 and tab(d, 1)["address"] == BRIDGE + "docs_intro" and tab(d, 0)["address"] == BRIDGE + "directory",
          [x["address"] for x in d["tabs"]])
    d = v.flow([(1, "outside=" + BRIDGE + "restart_node?a0=n01")], 5)
    check("a does-something link from another application is refused in a new tab",
          len(d["tabs"]) == 2 and "not opened" in texts(d, k=1), [(x["address"], texts(d, k=i)[:60]) for i, x in enumerate(d["tabs"])])
    d = v.flow([(1, "outside=" + BRIDGE + "docs_intro")], 5)
    check("a look-only link from another application opens", len(d["tabs"]) == 2 and tags(d, k=1)[:1] == ["heading"], tags(d, k=1)[:2])
    # ---- messages (requirement 18), with scripted offers: the wire waits for BEES (proposals/bees-served-caller.md)
    on = [(1, "setting=bees-test|receiving|true"), (1.2, "setting=bees-test|types|tempus_edge")]
    d = v.flow([(1.5, "offer=bees-test|Hello|first")], 2.5)
    check("with receiving off a message is not kept", d["messages"] == [] and d["unread"] == 0, d["messages"])
    d = v.flow(on + [(1.5, "offer=bees-test|Hello|first"), (1.7, "offer=bees-test|Status|second")], 2.5)
    check("with receiving on, messages are kept newest first and counted unread",
          [m["topic"] for m in d["messages"]] == ["Status", "Hello"] and d["unread"] == 2, (d["messages"], d["unread"]))
    d = v.flow(on + [(1.5, "offer=bees-test|Hello|first"), (2, "messages")], 3.5)
    check("opening the messages window marks them read", d["unread"] == 0 and d["messages"] and d["messages"][0]["read"], d["unread"])
    d = v.flow([(1, "go=tempus://192.0.2.9/home")], 3)
    check("an address on no added network gives the notice", "No network you have added" in tab(d)["notice"], tab(d)["notice"])


if __name__ == "__main__":
    sys.exit(main())
