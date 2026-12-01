"""Command vocabulary version 1, as ruled 2026-12-01: the definition is vocabulary/v1.md (this module only builds terms).
Each command is a tagged tuple carrying one map: {Tag, #{...}}.

Why a tagged tuple and not a bare map: the Silica encoder allows only one record variant in a sum, so a mixed list
of commands cannot be a list of maps in Silica (spike: testnet/experiments/etf-commands, error E2404). Map keys are
written in alphabetical order (what Silica does). Text is a binary. Request arguments are lists of binaries, because
a TRUST export takes `args <ElemType>`, one element type for the whole list.

The test network's nodes are Silica programs, whose records have fixed fields, so the optional keys are always
written here: a button's or form's request always carries `into` (empty: the reply starts a new render; rule 2.7 of
vocabulary/v1.md), a list always carries `ordered`, a quotation always carries `cite`, a field always carries `value`.
"""
from etf import Atom as A

VERSION = 1


def cmd(_name, **m):
    return (A(_name), m)


def vocabulary(): return cmd("vocabulary", version=VERSION)
def title(text): return cmd("title", text=text)
def language(tag): return cmd("language", tag=tag)
def keep(seconds): return cmd("keep", seconds=seconds)

def region(into, name): return cmd("region", into=into, name=name)
def clear(r): return cmd("clear", region=r)
def remove(r): return cmd("remove", region=r)

def heading(into, level, text): return cmd("heading", into=into, level=level, text=text)
def paragraph(into, *runs): return cmd("paragraph", into=into, runs=[plain(r) if isinstance(r, str) else r for r in runs])
def listing(into, items, ordered=False):
    return cmd("list", into=into, ordered=ordered, items=[[plain(r) if isinstance(r, str) else r for r in
                                                           (it if isinstance(it, list) else [it])] for it in items])
def quotation(into, text, cite=""): return cmd("quotation", into=into, runs=[plain(text)], cite=cite)
def preformatted(into, text): return cmd("preformatted", into=into, text=text)
def rule(into): return cmd("rule", into=into)

def plain(t): return (A("plain"), t)
def emph(t): return (A("emph"), t)
def strong(t): return (A("strong"), t)
def code(t): return (A("code"), t)
def link(text, to): return (A("link"), {"text": text, "to": to})

def request(name, *args): return {"name": name, "args": list(args)}
def acting_request(name, *args, into=""):
    """the request of a button or a form: `into` names the region its reply fills; empty starts a new render"""
    return {"name": name, "args": list(args), "into": into}
def block_link(into, text, to): return cmd("link_block", into=into, text=text, to=to)
def button(into, label, name, *args, target=""):
    return cmd("button", into=into, label=label, request=acting_request(name, *args, into=target))

def field_text(name, label, value=""): return (A("text"), {"name": name, "label": label, "value": value})
def field_choice(name, label, options, value=""):
    return (A("choice"), {"name": name, "label": label, "value": value,
                          "options": [{"value": v, "label": l} for v, l in options]})
def field_tick(name, label, value=False): return (A("tick"), {"name": name, "label": label, "value": value})
def form(into, fields, submit_label, submit_name, *args, target=""):
    return cmd("form", into=into, fields=fields, submit=acting_request(submit_name, *args, into=target), label=submit_label)

def image(into, alt, width, height, source, size):
    """an image fetched in parts: `source` is a request; the viewer adds offset and length as text arguments"""
    return cmd("image", into=into, alt=alt, width=width, height=height, source=source, size=size)
def image_data(into, alt, width, height, data):
    """an image carried whole in the reply"""
    return cmd("image", into=into, alt=alt, width=width, height=height, data=data)
def table(into, caption, columns, rows): return cmd("table", into=into, caption=caption, columns=columns, rows=rows)

def fetch(into, name, *args): return cmd("fetch", into=into, request=request(name, *args))
def refresh(into, every_s, name, *args): return cmd("refresh", into=into, every_s=every_s, request=request(name, *args))
