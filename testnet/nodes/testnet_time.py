"""The test network's token times and clock, in one place (owner, 2026-12-01: the network's tokens are valid for 2026-2046).

Every token the test network makes or uses is valid from VALID_FROM to VALID_UNTIL, real times, so a program that reads the
real clock (the viewer's TempusNode, OI-20) judges them valid until the end of 2046. The nodes are still externally driven
by BEES's test unit, whose clock is fixed: CLOCK, a real time inside the window. A client of the checks uses the same CLOCK
for its verifier, as the nodes do. TEST network only."""

VALID_FROM = 1767225600     # 2026-01-01T00:00:00Z
VALID_UNTIL = 2429913600    # 2047-01-01T00:00:00Z: valid through the last second of 2046
CLOCK = 1796083200          # 2026-12-01T00:00:00Z: the nodes' fixed test clock (was 1500)
SKEW = 10                   # seconds, as BEES's fixtures
