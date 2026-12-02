#!/usr/bin/env python3
"""Tests of the core through the C layer, with no window: builds events, runs build/core_drive, checks the commands.

    viewer/test/test_core.py           (after viewer/build.sh core)"""
import os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
VIEWER = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(VIEWER, "..", "testnet", "data"))
from etf import Atom as A, enc, dec  # noqa: E402

DRIVE = os.path.join(VIEWER, "build", "core_drive")
failures = 0


def build_drive():
    subprocess.check_call(["clang", "-O1", "-mmacosx-version-min=26.0", "-I", os.path.join(VIEWER, "host", "include"),
                           os.path.join(HERE, "core_drive.c"), os.path.join(VIEWER, "build", "libviewer_core.a"),
                           "-o", DRIVE])


def drive(text, timeout=20, program=None):
    """runs a driver with these event lines (from a file: the Silica runtime reads stdin too)"""
    import tempfile
    with tempfile.NamedTemporaryFile("w", suffix=".events", delete=False) as f:
        f.write(text)
    try:
        return subprocess.run([program or DRIVE, f.name], capture_output=True, text=True, timeout=timeout)
    finally:
        os.unlink(f.name)


def ev(tag, **keys):
    return enc((A(tag), dict(sorted(keys.items()))))


def run(script, timeout=20):
    """script: a list of event bytes, ("wait", ms) or "quit". Returns (commands as terms, exit line)."""
    lines = []
    for s in script:
        if s == "quit":
            lines.append("quit")
        elif isinstance(s, tuple):
            lines.append(f"wait {s[1]}")
        else:
            lines.append(s.hex())
    out = drive("\n".join(lines) + "\n", timeout)
    cmds, code = [], None
    for ln in out.stdout.splitlines():
        if ln.startswith("exit "):
            code = ln[5:]
        elif ln:
            cmds.append(dec(bytes.fromhex(ln)))
    return cmds, code, out.stderr


def check(what, ok, detail=""):
    global failures
    print(f"{'PASS' if ok else 'FAIL'}  {what}" + (f"   ({detail})" if not ok and detail else ""))
    if not ok:
        failures += 1


def tags(cmds):
    return [c[0] for c in cmds]


def notices(cmds):
    return [c[1]["text"].decode() for c in cmds if c[0] == "notice"]


def main():
    build_drive()

    cmds, code, err = run([("wait", 300), ev("start", stored=[], now=1796083200), ("wait", 200), "quit"])
    check("the core posts core_ready first", tags(cmds)[:1] == ["core_ready"], tags(cmds))
    check("start gives the network list (empty)", ("networks", {"list": []}) in [(c[0], c[1]) for c in cmds], cmds)
    check("quit posts core_stopping last", tags(cmds)[-1:] == ["core_stopping"], tags(cmds))
    check("an orderly stop ends with 0", code == "0", code)

    script = [("wait", 300), ev("start", stored=[], now=1796083200), ev("tab_opened", window=1, tab=1, ref=0)]
    addrs = ["tempus://127.0.0.1/home", "https://example.org/", "tempus://127.0.0.1/Home", "tempus://bad-.org/x"]
    for a in addrs:
        script.append(ev("address", tab=1, text=a))
    script += [("wait", 300), "quit"]
    cmds, code, err = run(script)
    n = notices(cmds)
    check("four addresses give four notices", len(n) == 4, n)
    if len(n) == 4:
        check("a good address of no added network names the host", "127.0.0.1" in n[0] and "Import" in n[0], n[0])
        check("another scheme is refused", "Only tempus://" in n[1], n[1])
        check("a bad name is refused", "1 to 64" in n[2], n[2])
        check("a bad host is refused", "host or port" in n[3], n[3])
    check("notices go to the tab", all(c[1]["tab"] == 1 for c in cmds if c[0] == "notice"))

    junk = [b"\x83junk", ev("no_such_event", x=1), enc((A("address"), {"tab": 1})), b""]
    cmds, code, err = run([("wait", 300)] + junk + [ev("tab_opened", window=1, tab=7, ref=0),
                                                    ev("address", tab=7, text="nope"), ("wait", 300), "quit"])
    check("bad events are dropped and the core goes on", notices(cmds)[-1:] and "not a tempus" in notices(cmds)[-1], notices(cmds))
    check("no actor failed on bad events", "report" not in tags(cmds), cmds)
    check("still stops in order", code == "0", code)

    print("core: %d failures" % failures)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
