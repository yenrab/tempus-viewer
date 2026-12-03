#!/usr/bin/env python3
"""The pace of requests (requirement 5.9): compiles the host's Pacer.swift with test/pacer/main.swift and runs it.

    viewer/test/test_pacer.py"""
import os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
VIEWER = os.path.dirname(HERE)
OUT = os.path.join(VIEWER, "build", "pacer_test")


def main():
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    subprocess.check_call(["swiftc", "-O", "-o", OUT, os.path.join(VIEWER, "app", "Sources", "TempusViewer", "Pacer.swift"),
                           os.path.join(HERE, "pacer", "main.swift")])
    return subprocess.call([OUT])


if __name__ == "__main__":
    sys.exit(main())
