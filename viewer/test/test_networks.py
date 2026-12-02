#!/usr/bin/env python3
"""Tests of the networks actor through the C layer (network-file/v1.md, host-interface 7.4), with no window. The host's
answers are scripted: the core numbers its refs 1, 2, 3 ... in the order it asks.

    viewer/test/test_networks.py        (after viewer/build.sh core; needs testnet/.deps/project-bees for the test network file)"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_core as t  # noqa: E402
from test_core import A, enc, dec, ev, run, check  # noqa: E402

TESTNET = os.path.join(HERE, "..", "..", "testnet")
os.environ.setdefault("BEES_ROOT", os.path.join(TESTNET, ".deps", "project-bees"))
sys.path.insert(0, os.path.join(TESTNET, "nodes"))
import network_file as nf  # noqa: E402

NOW = 1796083200
PUB = bytes(range(32))
NET = nf.network_file()
PKEY = nf.fx.PRODUCER_PUB


def netfile(**changes):
    m = dec(NET)
    for k, v in changes.items():
        if v is None:
            m.pop(k, None)
        else:
            m[k] = v
    return enc({A(k): v for k, v in m.items()})


def payload(kid=b"k1", sub=PUB, typ="tempus_edge", nbf=1767225600, exp=2429913600):
    return enc({A("kid"): kid, A("sub"): sub, A("typ"): A(typ), A("nbf"): nbf, A("exp"): exp})


def token(**kw):
    return b"\x01" * 64 + payload(**kw)


def passfile(tok):
    return enc({A("format"): 1, A("kind"): A("tempus_pass"), A("token"): tok})


def fields(kid=b"k1", sub=PUB, typ="tempus_edge", nbf=1767225600, exp=2429913600):
    return {"kid": kid, "sub": sub, "typ": typ.encode(), "nbf": nbf, "exp": exp}


def file_ev(data, name="x"):
    return ev("file", name=name, data=data)


START = [("wait", 300), ev("start", stored=[], now=NOW), ev("tab_opened", window=1, tab=1, ref=0)]
ADD = [file_ev(NET, "bees-test.tempusnet"), ("wait", 100), ev("confirm", ref=1, yes=True), ("wait", 100),
       ev("key_made", ref=1, network=b"bees-test", pub=PUB), ("wait", 100)]
PASS = [file_ev(passfile(token())), ("wait", 100),
        ev("token_checked", ref=2, result=A("ok"), fields=fields(), now=NOW), ("wait", 100)]
END = [("wait", 300), "quit"]


def by(cmds, tag):
    return [c[1] for c in cmds if c[0] == tag]


def notices(cmds):
    return [n["text"].decode() for n in by(cmds, "notice")]


def last_list(cmds):
    lists = by(cmds, "networks")
    return lists[-1]["list"] if lists else None


def main():
    t.build_drive()

    # ---- adding a network
    cmds, code, err = run(START + ADD + [ev("address", tab=1, text="tempus://127.0.0.1:24401/home")] + END)
    asks = by(cmds, "ask")
    check("a network file asks the person first", len(asks) == 1 and asks[0]["ref"] == 1, asks)
    if asks:
        check("the question names the label and the bridge", "TEMPUS test network" in asks[0]["text"].decode() and "127.0.0.1:24401" in asks[0]["text"].decode())
        check("the question carries the producer key for its fingerprint", asks[0]["key"] == PKEY)
    mk = by(cmds, "make_key")
    check("confirming asks the host to make a key", mk == [{"network": b"bees-test", "ref": 1}], mk)
    nets = by(cmds, "network")
    check("the host is given the network", len(nets) == 1 and nets[0]["network"] == b"bees-test", nets)
    if nets:
        n = nets[0]
        check("with its producer, bridge and sentinel", n["producer"] == {"key": PKEY, "kid": b"k1"}
              and n["bridges"][0]["port"] == 24401 and n["sentinels"][0]["host"] == b"127.0.0.1" and n["token"] == b"")
    stores = by(cmds, "store")
    check("the network list is kept", len(stores) == 1 and stores[0]["key"] == b"networks", stores)
    lst = last_list(cmds)
    check("the list shows it as needing a pass", lst and lst[0]["state"] == "needs_pass" and lst[0]["name"] == b"TEMPUS test network" and lst[0]["pub"] == PUB, lst)
    check("a notice says what comes next", any("needs a pass" in n for n in notices(cmds)), notices(cmds))
    check("the tabs learn the network's bridges (and that it has no pass yet)", any("has no valid pass" in n for n in notices(cmds)), notices(cmds))
    kept = stores[0]["value"] if stores else b""

    # ---- importing a pass
    cmds, code, err = run(START + ADD + PASS + END)
    ct = by(cmds, "check_token")
    check("a pass is checked by the host", len(ct) == 1 and ct[0]["ref"] == 2 and ct[0]["network"] == b"bees-test" and ct[0]["token"] == token(), ct)
    nets = by(cmds, "network")
    check("the host is given the token", nets and nets[-1]["token"] == token(), nets[-1:] and nets[-1]["token"][:8])
    lst = last_list(cmds)
    check("the list shows the pass and its expiry", lst and lst[0]["state"] == "ok" and lst[0]["exp"] == 2429913600, lst)
    with_pass = by(cmds, "store")[-1]["value"] if by(cmds, "store") else b""

    # ---- kept across runs
    cmds, code, err = run([("wait", 300), ev("start", stored=[{"key": b"networks", "value": with_pass}], now=NOW)] + END)
    lst = last_list(cmds)
    check("a kept list comes back at start", lst and lst[0]["state"] == "ok", lst)
    check("and the host is given the network again", len(by(cmds, "network")) == 1)
    cmds, code, err = run([("wait", 300), ev("start", stored=[{"key": b"networks", "value": with_pass}], now=2429913600 + 5)] + END)
    lst = last_list(cmds)
    check("an expired pass shows as expired", lst and lst[0]["state"] == "expired", lst)

    # ---- refused files
    bad = [
        ("a key file", enc({A("format"): 1, A("kind"): A("tempus_key"), A("network"): b"x", A("key"): PUB}), "key file"),
        ("a newer format", netfile(format=2), "newer viewer"),
        ("no bridges", netfile(bridges=[]), "bridges"),
        ("a bad port", netfile(bridges=[{A("host"): b"127.0.0.1", A("port"): 0, A("cert"): b"c"}]), "bridge 1: port"),
        ("a bad host", netfile(bridges=[{A("host"): b"bad host", A("cert"): b"c"}]), "bridge 1: host"),
        ("a sentinel by name", netfile(sentinels=[{A("host"): b"example.org", A("cert"): b"c"}]), "IPv4"),
        ("two equal bridges", netfile(bridges=[{A("host"): b"a.org", A("cert"): b"c"}, {A("host"): b"A.ORG", A("port"): 481, A("cert"): b"d"}]), "same host"),
        ("a short producer key", netfile(producer={A("kid"): b"k1", A("key"): b"short"}), "32 bytes"),
        ("a bad id", netfile(id=b"Bad Id"), "id is"),
        ("a float", enc({A("format"): 1, A("kind"): A("tempus_network")})[:-0] + b"", None),
        ("not ETF", b"hello", "not a TEMPUS"),
        ("a tuple inside", enc({A("format"): 1, A("kind"): A("tempus_network"), A("x"): (1, 2)}), "other than maps"),
        ("a pass for an unknown key", passfile(token(sub=bytes(32))), "does not hold"),
        ("a short token", passfile(b"x" * 10), "65 to 1024"),
    ]
    script = list(START)
    expect = []
    for what, data, words in bad:
        if words is None:
            continue
        script += [file_ev(data), ("wait", 50)]
        expect.append((what, words))
    cmds, code, err = run(script + END)
    got = notices(cmds)
    check("every bad file gives one notice and nothing else", len(got) == len(expect) and not by(cmds, "ask") and not by(cmds, "store"), got)
    for (what, words), text in zip(expect, got):
        check(f"refused: {what}", words in text, text)
    check("no actor failed", not by(cmds, "report"))

    # ---- a pass the core refuses after the host's check
    cases = [("signed under another kid", "ok", fields(kid=b"k0"), "another producer key"),
             ("not an edge pass", "ok", fields(typ="tempus_bridge"), "not a pass for a viewer"),
             ("expired", "ok", fields(exp=NOW - 1, nbf=NOW - 100), "expired"),
             ("a bad signature", "bad_signature", fields(), "signature does not verify")]
    for what, result, f, words in cases:
        cmds, code, err = run(START + ADD + [file_ev(passfile(token())), ("wait", 100),
                                             ev("token_checked", ref=2, result=A(result), fields=f, now=NOW)] + END)
        lst = last_list(cmds)
        check(f"pass refused: {what}", any(words in n for n in notices(cmds)) and lst and lst[0]["state"] == "needs_pass", notices(cmds)[-1:])

    # ---- declining, a clashing network, an update with a new producer key
    cmds, code, err = run(START + [file_ev(NET), ("wait", 100), ev("confirm", ref=1, yes=False)] + END)
    check("declining adds nothing", not by(cmds, "make_key") and not by(cmds, "store"))
    other = netfile(id=b"other-net")
    cmds, code, err = run(START + ADD + [file_ev(other)] + END)
    check("a second network with the same bridge is refused", any("already a bridge" in n for n in notices(cmds)), notices(cmds)[-1:])
    rotated = netfile(producer={A("kid"): b"k2", A("key"): bytes(32)})
    cmds, code, err = run(START + ADD + PASS + [file_ev(rotated), ("wait", 100), ev("confirm", ref=3, yes=True)] + END)
    asks = by(cmds, "ask")
    check("an update says the producer key changed", asks and "producer key has changed" in asks[-1]["text"].decode(), asks[-1:])
    lst = last_list(cmds)
    check("and the network then needs a new pass", lst and lst[0]["state"] == "needs_new_pass" and lst[0]["pub"] == PUB, lst)
    check("the host is no longer given the old token", by(cmds, "network")[-1]["token"] == b"")

    # ---- rename, export, remove
    cmds, code, err = run(START + ADD + [ev("rename", network=b"bees-test", name="My test net".encode()), ("wait", 100),
                                         ev("export_key", network=b"bees-test"), ("wait", 100),
                                         ev("remove_network", network=b"bees-test")] + END)
    lists = by(cmds, "networks")
    check("a rename shows in the list", any(l["list"] and l["list"][0]["name"] == b"My test net" for l in lists))
    wf = by(cmds, "write_file")
    check("export writes the key file", len(wf) == 1 and wf[0]["suggested"] == b"bees-test.tempuskey", wf)
    if wf:
        check("the key file is the format of network-file 5.4",
              dec(wf[0]["data"]) == {"format": 1, "key": PUB, "kind": "tempus_key", "network": b"bees-test"}, dec(wf[0]["data"]))
    check("remove forgets the network in the host", by(cmds, "forget_network") == [{"network": b"bees-test"}])
    check("and empties the list", lists and lists[-1]["list"] == [])
    check("all stopped in order", code == "0", code)

    print("networks: %d failures" % t.failures)
    return 1 if t.failures else 0


if __name__ == "__main__":
    sys.exit(main())
