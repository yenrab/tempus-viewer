#!/usr/bin/env python3
"""Writes the test network's network file (network-file/v1.md section 4): TEST ONLY.

    BEES_ROOT=... network_file.py OUT.tempusnet

The producer key and kid are BEES's fixed test producer (tools/bees_tempus_fixtures.py); the bridge (127.0.0.1:24401)
and the sentinel (127.0.0.1:24430) are the test network's, with the certificates its nodes present
(trials/t5_tempus_tls/certs/bridge.pem and sentinel.pem in the BEES clone). Anyone can make this file and its keys: it is
for the test network only and must never be published as a real network's."""
import base64, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "data"))
from etf import Atom as A, enc  # noqa: E402

ROOT = os.environ.get("BEES_ROOT") or sys.exit("set BEES_ROOT to the project-bees clone (testnet/.deps/project-bees)")
sys.path.insert(0, os.path.join(ROOT, "tools"))
import bees_tempus_fixtures as fx  # noqa: E402

CERTS = os.path.join(ROOT, "trials", "t5_tempus_tls", "certs")


def der(name):
    text = open(os.path.join(CERTS, name)).read()
    body = text.split("-----BEGIN CERTIFICATE-----")[1].split("-----END CERTIFICATE-----")[0]
    return base64.b64decode("".join(body.split()))


def network_file():
    return enc({
        A("format"): 1,
        A("kind"): A("tempus_network"),
        A("id"): b"bees-test",
        A("label"): "TEMPUS test network".encode(),
        A("producer"): {A("kid"): fx.KID.encode(), A("key"): fx.PRODUCER_PUB},
        A("bridges"): [{A("host"): b"127.0.0.1", A("port"): 24401, A("cert"): der("bridge.pem")}],
        A("sentinels"): [{A("host"): b"127.0.0.1", A("port"): 24430, A("cert"): der("sentinel.pem")}],
    })


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    open(sys.argv[1], "wb").write(network_file())
    print("wrote", sys.argv[1])
