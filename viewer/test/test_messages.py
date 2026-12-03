#!/usr/bin/env python3
"""Tests of the messages actor through the C layer (requirement 18, phase 2), with no window: the rules a received
message must pass (18.2), the messages kept (18.5.4), the settings (18.6), sending from the compose form (18.1), and
when the host must listen and join gossip (18.2.1, 18.3.4). The host's side is scripted (requirement 18.9.2: golden
trials of the part that holds the rules).

    viewer/test/test_messages.py        (after viewer/build.sh core)"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_core as t  # noqa: E402
from test_core import A, enc, dec, ev, run, check  # noqa: E402
import test_networks as n  # noqa: E402

READY = n.START + n.ADD + n.PASS
P1 = bytes([1]) * 64
P2 = bytes([2]) * 64


def offer(k, sender=P1, topic=b"hello", body=b"a body", typ="tempus_edge", network=b"bees-test"):
    return ev("offer", offer=k, network=network, sender=sender, typ=typ.encode(), addr=b"127.0.0.1:24500", topic=topic, body=body)


def setting(key, value, network=b"bees-test"):
    return [ev("setting", network=network, key=key.encode(), value=value.encode()), ("wait", 100)]


def verdicts(cmds):
    return {v["offer"]: v["accept"] in (True, "true") for v in n.by(cmds, "verdict")}


def last(cmds, tag):
    x = n.by(cmds, tag)
    return x[-1] if x else None


ON = setting("receiving", "true") + setting("types", "tempus_edge")


def main():
    t.build_drive()

    # ---- the starting values: receiving off, no sender types, nothing listening (18.2.2, 18.2.3)
    cmds, code, err = run(READY + [offer(1), ("wait", 200)] + n.END)
    s = last(cmds, "message_settings")
    check("each network's settings start with receiving off and no sender types",
          s and s["nets"] == [{"id": b"bees-test", "receiving": "false", "types": [], "blocked": []}] or
          s and [(x["id"], x["receiving"] in (False, "false"), x["types"]) for x in s["nets"]] == [(b"bees-test", True, [])], s)
    check("the viewer's starting values: port 24481, rate 10, cap 1000", s and (s["port"], s["rate"], s["cap"]) == (24481, 10, 1000), s)
    check("a message with receiving off is refused", verdicts(cmds) == {1: False}, verdicts(cmds))
    check("nothing listens and no gossip is joined", not n.by(cmds, "gossip") and not n.by(cmds, "listen"), (n.by(cmds, "gossip"), n.by(cmds, "listen")))

    # ---- receiving on: the listener and gossip (18.2.1, 18.3.4); the sender types decide (18.2.3)
    cmds, code, err = run(READY + setting("receiving", "true") + [offer(1), ("wait", 200)] + n.END)
    check("receiving on joins the network's gossip", n.by(cmds, "gossip") == [{"network": b"bees-test", "on": "true"}] or
          [(g["network"], g["on"] in (True, "true")) for g in n.by(cmds, "gossip")] == [(b"bees-test", True)], n.by(cmds, "gossip"))
    check("and the listener starts on the port", n.by(cmds, "listen") == [{"advertise": b"", "port": 24481}], n.by(cmds, "listen"))
    check("the settings are kept (7.6)", any(x["key"] == b"messages" for x in n.by(cmds, "store")))
    check("with no sender type accepted a message is still refused", verdicts(cmds) == {1: False}, verdicts(cmds))
    cmds, code, err = run(READY + ON + [offer(1), ("wait", 200), offer(2, typ="tempus_bridge"), ("wait", 200)] + n.END)
    check("an accepted type is let in, another is refused", verdicts(cmds) == {1: True, 2: False}, verdicts(cmds))
    m = last(cmds, "messages")
    check("the message is kept and counted unread (18.5)", m and m["unread"] == 1 and len(m["list"]) == 1 and m["list"][0]["sender"] == P1
          and m["list"][0]["topic"] == b"hello" and m["list"][0]["body"] == b"a body" and m["list"][0]["network"] == b"bees-test", m)

    # ---- bounds (18.2.6), the block list (18.2.4), the rate (18.2.5)
    cmds, code, err = run(READY + ON + [offer(1, topic=b""), offer(2, topic=b"x" * 33), offer(3, topic=b"x" * 32),
                                        offer(4, body=b"b" * 16385), offer(5, body=b"b" * 16384), offer(6, sender=b"short"), ("wait", 300)] + n.END)
    check("a topic of 1 to 32 bytes and a body of at most 16,384 bytes, from a 64-byte peer id",
          verdicts(cmds) == {1: False, 2: False, 3: True, 4: False, 5: True, 6: False}, verdicts(cmds))
    cmds, code, err = run(READY + ON + [ev("block", network=b"bees-test", peer=P1), ("wait", 100), offer(1), offer(2, sender=P2), ("wait", 200)]
                          + [ev("unblock", network=b"bees-test", peer=P1), ("wait", 100), offer(3), ("wait", 200)] + n.END)
    check("a blocked sender is refused, another is not, and unblocking lets it in", verdicts(cmds) == {1: False, 2: True, 3: True}, verdicts(cmds))
    s = [x for x in n.by(cmds, "message_settings") if x["nets"] and x["nets"][0]["blocked"]]
    check("the block list is in the settings", s and s[-1]["nets"][0]["blocked"] == [P1], s[-1:] if s else None)
    cmds, code, err = run(READY + ON + [offer(k) for k in range(1, 12)] + [offer(12, sender=P2), ("wait", 400)] + n.END)
    v = verdicts(cmds)
    check("at most 10 messages a minute from one sender", [v[k] for k in range(1, 12)] == [True] * 10 + [False] and v[12], v)
    cmds, code, err = run(READY + ON + setting("rate", "2", b"") + [offer(1), offer(2), offer(3), ("wait", 300)] + n.END)
    check("the rate is a setting", verdicts(cmds) == {1: True, 2: True, 3: False}, verdicts(cmds))

    # ---- the stored cap (18.5.4) and reading
    senders = [bytes([k]) * 64 for k in range(10, 15)]
    cmds, code, err = run(READY + ON + setting("cap", "3", b"") + [offer(k, sender=s, topic=b"t%d" % k) for k, s in enumerate(senders, 1)] + [("wait", 300)] + n.END)
    m = last(cmds, "messages")
    check("at most the cap is kept, newest first, the oldest dropped", m and [x["topic"] for x in m["list"]] == [b"t5", b"t4", b"t3"], m and [x["topic"] for x in m["list"]])
    cmds, code, err = run(READY + ON + [offer(1), offer(2, sender=P2), ("wait", 200), ev("messages_read"), ("wait", 200)] + n.END)
    m = last(cmds, "messages")
    check("opening the messages marks them read", m and m["unread"] == 0 and len(m["list"]) == 2, m and m["unread"])

    # ---- settings refused, port and advertised address followed (18.4, 18.6)
    cmds, code, err = run(READY + ON + setting("port", "0", b"") + setting("port", "25000", b"") + setting("advertise", "10.0.0.5:25000", b"") + n.END)
    check("a bad port is refused with a notice", any("listening port" in x for x in n.notices(cmds)), n.notices(cmds))
    check("the listener follows the port and the advertised address", n.by(cmds, "listen")[-1] == {"advertise": b"10.0.0.5:25000", "port": 25000}, n.by(cmds, "listen"))
    cmds, code, err = run(READY + ON + setting("receiving", "false") + n.END)
    g = [(x["network"], x["on"] in (True, "true")) for x in n.by(cmds, "gossip")]
    check("receiving off leaves gossip and stops the listener", g == [(b"bees-test", True), (b"bees-test", False)] and n.by(cmds, "listen")[-1]["port"] == 0, (g, n.by(cmds, "listen")))

    # ---- kept across runs
    cmds, code, err = run(READY + ON + [ev("block", network=b"bees-test", peer=P2), ("wait", 200)] + n.END)
    kept = [x for x in n.by(cmds, "store") if x["key"] == b"messages"][-1]["value"]
    nets = [x for x in n.by(cmds, "store") if x["key"] == b"networks"][-1]["value"]
    cmds, code, err = run([("wait", 300), ev("start", stored=[{"key": b"networks", "value": nets}, {"key": b"messages", "value": kept}], now=n.NOW), ("wait", 300), offer(1), offer(2, sender=P2), ("wait", 200)] + n.END)
    check("settings and the block list come back at start", verdicts(cmds) == {1: True, 2: False}, verdicts(cmds))
    check("and so do the listener and gossip", n.by(cmds, "listen") and n.by(cmds, "gossip"), (n.by(cmds, "listen"), n.by(cmds, "gossip")))

    # ---- sending (18.1)
    good = dict(ref=7, network=b"bees-test", to=P2, addr=b"127.0.0.1:24500", topic=b"hi", body=b"hello there")
    cmds, code, err = run(READY + [ev("compose", **good), ("wait", 200)] + n.END)
    check("a valid message goes to the host to send", n.by(cmds, "send_message") == [{"addr": b"127.0.0.1:24500", "body": b"hello there", "network": b"bees-test", "req": 1, "to": P2, "topic": b"hi"}], n.by(cmds, "send_message"))
    cmds, code, err = run(READY + [ev("compose", **good), ("wait", 200), ev("sent", req=1, result=A("ok"), reply=b""), ev("compose", **dict(good, ref=8)), ("wait", 200),
                                   ev("sent", req=2, result=A("failed"), reply=b""), ("wait", 200)] + n.END)
    r = n.by(cmds, "send_result")
    check("the form is told the reply, or not delivered (18.1.3)", [(x["ref"], x["result"]) for x in r] == [(7, b"ok"), (8, b"failed")] and r[1]["text"] == b"Not delivered.", r)
    bad = [(dict(good, to=b"x" * 10), "key"), (dict(good, addr=b"nohost:"), "address"), (dict(good, topic=b""), "topic"),
           (dict(good, body=b"b" * 16385), "body"), (dict(good, network=b"other"), "pass")]
    cmds, code, err = run(READY + [x for g2, _ in bad for x in (ev("compose", **g2), ("wait", 100))] + n.END)
    r = n.by(cmds, "send_result")
    check("a message that cannot be sent is refused by the core, with why", len(r) == len(bad) and not n.by(cmds, "send_message")
          and all(x["result"] == b"invalid" and w in x["text"].decode() for x, (_, w) in zip(r, bad)), [x["text"] for x in r])

    # ---- a removed network's settings go with it (4.8)
    cmds, code, err = run(READY + ON + [ev("remove_network", network=b"bees-test"), ("wait", 300)] + n.END)
    check("removing the network removes its message settings and leaves its gossip", last(cmds, "message_settings")["nets"] == []
          and n.by(cmds, "listen")[-1]["port"] == 0, (last(cmds, "message_settings"), n.by(cmds, "listen")))
    check("no actor failed", not n.by(cmds, "report"))
    check("all stopped in order", code == "0", code)

    print("messages: %d failures" % t.failures)
    return 1 if t.failures else 0


if __name__ == "__main__":
    sys.exit(main())
