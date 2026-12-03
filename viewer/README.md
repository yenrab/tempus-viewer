# The TEMPUS viewer

The macOS viewer (requirements: `../TEMPUS-viewer-requirements.md`): a Silica core inside a SwiftUI host, joined by the
C layer and ETF messages of `../host-interface/v1.md`.

| Directory | Holds |
| --- | --- |
| `core/` | The Silica core. `*.silica.in` files have `$NAME$` types substituted from `types.def` by `gen.py` (Silica has no type aliases). |
| `host/` | The C layer (host-interface section 2): the event queue and the command hand-off. |
| `app/` | The SwiftUI host, a Swift package that depends on BEES's Swift library in place (requirement 2.7). |
| `test/` | `test_core.py`, `test_networks.py`, `test_render.py`: the core driven through the C layer with no window (`core_drive.c`, which reads its events from a file). `test_check.py`: the reply checker against the conformance set and every reference reply, through a TEST ONLY program (`dangerous_check_test.silica.in`). |

## Building and running

    tools/make_signing_cert.sh # once per machine: the development signing identity (see Decisions)
    viewer/build.sh            # the core, the host and build/TEMPUS Viewer.app
    viewer/build.sh core       # the core and the C layer only (build/libviewer_core.a)
    viewer/test/test_core.py   # after build.sh core
    viewer/test/test_networks.py
    viewer/test/test_check.py
    viewer/test/test_render.py

Against the live test network (`testnet/network.sh start`), in a state kept apart from the person's (no Keychain):

    export VIEWER_STATE_DIR=/some/dir/state VIEWER_TEST_KEYS=/some/dir/keys
    APP="viewer/build/TEMPUS Viewer.app/Contents/MacOS/TempusViewer"
    VIEWER_IMPORT=bees-test.tempusnet VIEWER_YES=1 VIEWER_SAVE_DIR=/some/dir VIEWER_EXPORT=bees-test VIEWER_QUIT_AFTER=4 "$APP"
    tools/test-pass/.build/release/test-pass /some/dir/bees-test.tempuskey
    VIEWER_IMPORT=/some/dir/bees-test.tempuspass VIEWER_QUIT_AFTER=3 "$APP"
    VIEWER_GOTO=tempus://127.0.0.1:24401/home "$APP"

A test network file: `BEES_ROOT=testnet/.deps/project-bees python3 testnet/nodes/network_file.py bees-test.tempusnet`.
A test pass for a key file the viewer exported: `tools/test-pass/build.sh`, then
`tools/test-pass/.build/release/test-pass bees-test.tempuskey` (TEST ONLY, requirement 4.9).
    open "viewer/build/TEMPUS Viewer.app"

The Silica compiler is the latest release, downloaded into `.deps/` (`../tools/silica_release.sh`, requirement 2.9).
`BEES_ROOT` (default `../project-bees`) and `OPENSSL_PREFIX` (default `/opt/homebrew/opt/openssl`) are taken from the
environment. Development hooks (`app/Sources/TempusViewer/DevHooks.swift`): `VIEWER_GOTO`, `VIEWER_SNAPSHOT`,
`VIEWER_QUIT_AFTER`, `VIEWER_TRACE`, `VIEWER_IMPORT`, `VIEWER_YES`, `VIEWER_SAVE_DIR`, `VIEWER_EXPORT`, `VIEWER_NETWORKS`,
`VIEWER_STATE_DIR`, `VIEWER_TEST_KEYS` (TEST: seeds in files, never for real keys).

## Phase 1: browsing (no messages)

| Milestone | What | State |
| --- | --- | --- |
| 1 | Skeleton: build, C layer, supervision tree (poster, poller, pump, router, networks, tabs, failure reporter), host codec, windows as system tabs, address bar, address parsing, notices, orderly quit, the stopped-core message (2.10) | done 2026-12-02 |
| 2 | Networks: network and pass files checked in the core, keys made and kept in the Keychain, token check with the BEES library, the network list window, kept state | done 2026-12-02 |
| 3 | Requests and replies: `request`/`outcome` through the BEES library, the reply checker (structural ETF walk, OI-28) against the 50 conformance cases, render assembly | done 2026-12-02: pages of the live test network render; `fetch` and images in parts wait for milestone 4 |
| 4 | Acting: links, buttons, forms, regions, `fetch`, `refresh`, images in parts, history, kept copies, the mark query for outside links, slowing down | |
| 5 | The shell: the menus of `../shell/menus-v1.md`, find in page, the details panel; the flow tests against the test network | |

## Decisions and findings so far

- **Messages between actors are ETF strings, and every child of the root supervisor shares one state record** (`$CS$`),
  each actor using its own fields: a supervisor's children must share one message type and one state type. Commands are
  written byte by byte (`vw_etf`), because a region's content is a list of items of many shapes; events are decoded with
  Silica's typed `decode` into a sum of tagged tuples, which Silica allows (one sum per actor).
- **Owner rulings of 2026-12-03** (were assumptions AD-1 to AD-3): address arguments are `?a0=x&a1=y`, the values in
  order, keys labels only, percent-decoded (requirement 3.8, `core/vw_address.silica`); a name is the function of module
  `viewer` (5.12, `Requests.swift`); the viewer advertises `127.0.0.1:1` until it listens (5.13). Also ruled: the mark
  query is `viewer:tempus_mark/1`, never held (5.11); 10 requests per second and 2 in flight per network, with back-off
  after a failure (5.9; lower than the owner's 10,000 per second because a bridge scores every refusal and locks a key out
  above its limit); the window layout (13.1.1) and settings (13.1.6). The test network's `bees-test` network and its
  Keychain key stay in the owner's app state for browsing by hand; the name and bundle id stay placeholders.
- **`main` is region depth 0**: 32 regions nested inside it is the limit (vocabulary 2.8, as the generator counts).
- **A whole image is carried in its item as `data`** (`host-interface/v1.md` 12); images in parts are milestone 4.
- **Test drivers must not read events from stdin**: the Silica runtime reads stdin too, and the two readers took bytes
  from each other, which first looked like corrupted strings (2026-12-02). `core_drive` reads its events from a file.
- **The release link must not dead-strip**: with SwiftPM's default release dead-stripping the Silica runtime faults at
  start (`[silica] fault at 0x1`, status 70). `build.sh` passes `--disable-dead-strip`.
- **The reply to `applicationShouldTerminate` goes through the run loop**, not the main queue, or a quit started from a
  main-queue block deadlocks.
- **Keys are kept in the login (file-based) Keychain**, as generic passwords (service = bundle identifier, account =
  network id). The data-protection Keychain needs a real signed build (OI-12).
- **Builds are signed with a self-signed development identity**, "TEMPUS Viewer Development", made once per machine by
  `../tools/make_signing_cert.sh` (decided 2026-12-03). Every build then has the same designated requirement, so the
  Keychain's "Always Allow" lasts across rebuilds. Without the identity, `build.sh` signs ad hoc and macOS asks again
  after each rebuild. A shipped viewer needs a Developer ID instead.
- Changes to `../host-interface/v1.md` while building are listed in its section 12.
- Silica details met while writing the core: `ref`, `bytes` and `region` cannot name parameters (nor `bytes` a record
  field); `\u` escapes are not allowed in strings (write the character); `atom`, `send` and other builtin names cannot name functions; there is no
  generic `reverse` or `length` for lists (`vw_etf` has the ones the core needs); `empty`/`prepend` take the memory
  space (`prepend[T, mem(normal)]`); effects are local to the function that needs them.
