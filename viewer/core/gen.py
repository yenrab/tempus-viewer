#!/usr/bin/env python3
"""Writes each core/*.silica.in as OUT_DIR/*.silica, with $NAME$ replaced from types.def (Silica has no type aliases).

A line `//! setters NAME ...` is replaced by one function per field of each record type NAME of types.def:
`fn name_field(x: $NAME$, v: T) -> $NAME$`, the record with that field changed (Silica has no record update syntax).

    gen.py OUT_DIR"""
import os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))


def load_defs():
    defs = {}
    for line in open(os.path.join(HERE, "types.def")):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        name, _, value = line.partition("=")
        defs[name.strip()] = value.strip()
    return defs


DEFS = load_defs()


def expand(text, depth=0):
    if depth > 20:
        sys.exit("types.def: names refer to each other in a loop")
    out = re.sub(r"\$([A-Z0-9_]+)\$", lambda m: DEFS[m.group(1)] if m.group(1) in DEFS else sys.exit(f"unknown ${m.group(1)}$"), text)
    return out if out == text else expand(out, depth + 1)


def fields(name):
    """the (field, type) pairs of a record type of types.def, types unexpanded"""
    body = DEFS[name].strip()
    if not (body.startswith("{") and body.endswith("}")):
        sys.exit(f"setters: {name} is not a record")
    out, depth, cur = [], 0, ""
    for ch in body[1:-1]:
        if ch in "[({":
            depth += 1
        elif ch in "])}":
            depth -= 1
        if ch == "," and depth == 0:
            out.append(cur); cur = ""
        else:
            cur += ch
    if cur.strip():
        out.append(cur)
    pairs = []
    for f in out:
        k, _, t = f.partition(":")
        pairs.append((k.strip(), t.strip()))
    return pairs


def setters(names):
    lines = []
    for name in names:
        fs = fields(name)
        for k, t in fs:
            rest = ", ".join(f"{f}: {'v' if f == k else 'x.' + f}" for f, _ in fs)
            lines.append(f"fn {name.lower()}_{k}(x: ${name}$, v: {t}) -> ${name}$ {{ {{ {rest} }} }}")
    return "\n".join(lines)


def expand_file(text):
    text = re.sub(r"^//! setters ([A-Z0-9_ ]+)$", lambda m: setters(m.group(1).split()), text, flags=re.M)
    return expand(text)


if __name__ == "__main__":
    out_dir = sys.argv[1]
    for f in sorted(os.listdir(HERE)):
        if f.endswith(".silica.in"):
            open(os.path.join(out_dir, f[:-3]), "w").write(expand_file(open(os.path.join(HERE, f)).read()))
        elif f.endswith(".silica"):
            open(os.path.join(out_dir, f), "w").write(open(os.path.join(HERE, f)).read())
