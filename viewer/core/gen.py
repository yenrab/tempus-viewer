#!/usr/bin/env python3
"""Writes each core/*.silica.in as OUT_DIR/*.silica, with $NAME$ replaced from types.def (Silica has no type aliases).

    gen.py OUT_DIR"""
import os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
defs = {}
for line in open(os.path.join(HERE, "types.def")):
    line = line.strip()
    if not line or line.startswith("#"):
        continue
    name, _, value = line.partition("=")
    defs[name.strip()] = value.strip()

def expand(text, depth=0):
    if depth > 20:
        sys.exit("types.def: names refer to each other in a loop")
    out = re.sub(r"\$([A-Z0-9_]+)\$", lambda m: defs[m.group(1)] if m.group(1) in defs else sys.exit(f"unknown ${m.group(1)}$"), text)
    return out if out == text else expand(out, depth + 1)

out_dir = sys.argv[1]
for f in sorted(os.listdir(HERE)):
    if f.endswith(".silica.in"):
        open(os.path.join(out_dir, f[:-3]), "w").write(expand(open(os.path.join(HERE, f)).read()))
    elif f.endswith(".silica"):
        open(os.path.join(out_dir, f), "w").write(open(os.path.join(HERE, f)).read())
