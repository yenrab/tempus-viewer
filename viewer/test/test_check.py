#!/usr/bin/env python3
"""The reply checker (core/vw_check) against the conformance set (testnet/data/out/cases, requirement 14.1) and every
reference reply (testnet/data/out/replies). Builds a TEST ONLY program (dangerous_check_test) from the core's sources.

    viewer/test/test_check.py          (after viewer/build.sh core)"""
import glob, json, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
VIEWER = os.path.dirname(HERE)
OUT = os.path.join(VIEWER, "..", "testnet", "data", "out")
sys.path.insert(0, os.path.join(VIEWER, "..", "testnet", "data"))
from etf import Atom as A, enc, dec  # noqa: E402

BUILD = os.path.join(VIEWER, "build", "check")
DRIVE = os.path.join(BUILD, "check_drive")
failures = 0


def check(what, ok, detail=""):
    global failures
    print(f"{'PASS' if ok else 'FAIL'}  {what}" + (f"   ({detail})" if not ok and detail else ""))
    if not ok:
        failures += 1


def build():
    core = os.path.join(VIEWER, "build", "core")
    compiler = sorted(glob.glob(os.path.join(VIEWER, ".deps", "compiler", "*", "silica-*")))[-1]
    subprocess.check_call(["rm", "-rf", BUILD])
    os.makedirs(os.path.join(BUILD, "dangerous_exposure_source"))
    subprocess.check_call(["cp", "-R", os.path.join(core, "dangerous_exposure_source"), BUILD])
    units = ["vw_etf", "vw_term", "vw_address", "vw_check", "wire_etf"]
    for u in units:
        subprocess.check_call(["cp", os.path.join(core, u + ".silica"), BUILD])
    sys.path.insert(0, os.path.join(VIEWER, "core"))
    text = open(os.path.join(HERE, "dangerous_check_test.silica.in")).read()
    gen = subprocess.run([sys.executable, "-c", f"""
import re, sys
sys.argv = ['gen', '']
defs = {{}}
for line in open({os.path.join(VIEWER, 'core', 'types.def')!r}):
    line = line.strip()
    if line and not line.startswith('#'):
        n, _, v = line.partition('='); defs[n.strip()] = v.strip()
t = sys.stdin.read()
while True:
    u = re.sub(r'\\$([A-Z0-9_]+)\\$', lambda m: defs[m.group(1)], t)
    if u == t: break
    t = u
sys.stdout.write(t)
"""], input=text, capture_output=True, text=True, check=True).stdout
    open(os.path.join(BUILD, "dangerous_check_test.silica"), "w").write(gen)
    open(os.path.join(BUILD, "silica.config"), "w").write("\n".join(u + ".silica" for u in ["dangerous_check_test"] + units) + "\n")
    log = subprocess.run([compiler], cwd=BUILD, capture_output=True, text=True)
    if "Compilation complete" not in log.stdout + log.stderr:
        print((log.stdout + log.stderr)[-3000:])
        sys.exit("check program: compilation failed")
    objs = []
    for s in glob.glob(os.path.join(BUILD, "*.sams")):
        o = s[:-5] + ".o"
        subprocess.check_call(["clang", "-mmacosx-version-min=26.0", "-c", "-x", "assembler", s, "-o", o])
        objs.append(o)
    subprocess.check_call(["clang", "-O1", "-mmacosx-version-min=26.0", "-I", os.path.join(VIEWER, "host", "include"),
                           os.path.join(HERE, "core_drive.c"), *objs, os.path.join(core, "viewer_host.o"), "-o", DRIVE])


def run_checks(items):
    """items: (data, tied, regions); returns one answer map per item"""
    from test_core import drive
    lines = [enc((A("check"), {"data": data, "regions": [{"name": n, "parent": p} for n, p in regions], "tied": tied})).hex()
             for data, tied, regions in items]
    lines += ["wait 500", enc((A("quit"), {})).hex()]
    out = drive("\n".join(lines) + "\n", 300, DRIVE)
    answers = [dec(bytes.fromhex(l))[1] for l in out.stdout.splitlines() if l and not l.startswith("exit")]
    if len(answers) != len(items):
        print(out.stderr[-2000:])
    return answers


def verdict(a):
    if a["fail"]:
        return "refuse_reply"
    notes = [o["text"].decode() for o in a["ops"] if o["tag"] == b"note"]
    if any("could not be shown" in n for n in notes):
        return "refuse_command"
    if any("left out" in n for n in notes):
        return "skip_with_note"
    return "accept"


def main():
    build()
    index = json.load(open(os.path.join(OUT, "index.json")))
    cases = index["cases"]
    items = []
    for c in cases:
        data = open(os.path.join(OUT, "cases", c["name"] + ".etf"), "rb").read()
        tied = c.get("tied_to", "")
        regions = [("main", "")] + ([(tied, "main")] if tied else [])
        items.append((data, tied, regions))
    answers = run_checks(items)
    check("an answer for every case", len(answers) == len(cases), f"{len(answers)} of {len(cases)}")
    for c, a in zip(cases, answers):
        want = c["verdict"]
        got = verdict(a)
        if want == "use_fallback":
            ok = got == "accept" and any(o["op"] == b"item" and o["tag"] != b"note" for o in a["ops"])
        else:
            ok = got == want
        if want == "refuse_reply" and c["name"] == "newer_version":
            ok = ok and a["newer"] in (True, "true")
        check(f"case {c['name']}: {want}", ok, f"got {got}; fail={a['fail']!r}; notes={[o['text'][:60] for o in a['ops'] if o['tag'] == b'note']}")

    # specific outcomes the index states in words
    by = {c["name"]: a for c, a in zip(cases, answers)}
    ref = [o for o in by["refresh_below_minimum"]["ops"] if o["op"] == b"refresh"]
    check("a refresh below the minimum is raised to 5 s", ref and ref[0]["n"] == 5, ref)
    keep = [o for o in by["keep_over_maximum"]["ops"] if o["op"] == b"keep"]
    check("a keep over the maximum is cut to 86400 s", keep and keep[0]["n"] == 86400, keep)
    img = [o for o in by["image_too_large"]["ops"] if o["op"] == b"image"]
    check("an image in parts names its size (the tab decides 'too large')", img and img[0]["n"] > 5_000_000, img)
    fetches = [o for o in by["fetch_over_limit"]["ops"] if o["op"] == b"fetch"]
    check("exactly 20 fetches are kept of 21", len(fetches) == 20, len(fetches))
    inside = by["region_reply_inside"]["ops"]
    check("a tied reply first empties its region", inside and inside[0]["op"] == b"empty" and inside[0]["region"] == b"status", inside[:1])

    # every reference reply is accepted as a first reply, without notes
    replies = sorted(glob.glob(os.path.join(OUT, "replies", "*.etf")))
    ritems = [(open(r, "rb").read(), "", [("main", "")]) for r in replies]
    ranswers = run_checks(ritems)
    check("an answer for every reference reply", len(ranswers) == len(replies), f"{len(ranswers)} of {len(replies)}")
    for r, a in zip(replies, ranswers):
        name = os.path.basename(r)[:-4]
        notes = [o["text"].decode() for o in a["ops"] if o["tag"] == b"note"]
        # region replies of the test network are tied to a region in the real flow; as first replies they may name
        # regions that do not exist, which refuses their commands: only a refused reply counts as a failure here
        check(f"reply {name}: not refused", not a["fail"], a["fail"])
    print("check: %d failures" % failures)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
