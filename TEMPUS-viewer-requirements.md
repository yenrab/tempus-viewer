# TEMPUS viewer: requirements

Status: first draft, written 2026-11-23 from an interview with the owner. It follows
`TEMPUS-viewer-design.md` (the design notes, which hold the options considered and the BQ numbers cited here). Every
requirement below was either ruled by the owner in the interview or is a stated consequence of a ruling. Where the
owner has not ruled, the item is in section 15 and is not a requirement.

Revision 2026-11-24: after reading `project-bees` and `silica` the owner ruled on the points in section 15 (OI-3
partly, OI-6, the network client, call arguments, the test network, passes, domain names, the compiler). Those
rulings are folded into sections 2, 3, 4, 5, 14, 15 and 16.

Revision 2026-11-24 (messages): the owner ruled OM-1 to OM-19 of `proposals/tempus-node-messages.md`. The viewer sends and
receives node-to-node messages in version 1, so it is no longer only a client of a bridge: it listens while the app is
open and joins gossip as an edge. The change is in sections 1.5, 2.7, 2.8, 4, 11, 13.1, 14, 16, 17 and the new section 18,
and in open items OI-12 and OI-20 to OI-25.

Revision 2026-11-30: the owner ruled that the viewer stays a Silica application and does not become all Swift,
because supervision trees are vital to the design (requirement 2.1). The Swift library's gossip peer is now its
`TempusNode` module (BEES commit e3ffc7d); requirement 2.7, sections 18.3 and 18.8, and open items OI-19 and OI-23
name it. The owner also ruled OI-5: no connection reuse for now (requirement 5.8), and, after the OI-27 spike, what
the window does when the root supervisor gives up (requirement 2.10). Later the same day: OI-11 closed, OI-9 (part
size, requirement 8.4) and OI-26 (Silica may open windows and tabs, requirement 2.5) ruled, and in section 18 the
acknowledgement (18.2.7) and gossip only with receiving on (18.3.4); and requirements 2.11 to 2.13 (actors that continue by
messaging themselves are restarted after a replacement; no sending by name from the reporter or unsupervised actors;
buffers returned to Silica are malloc'ed or null).

Revision 2026-12-01: the owner ruled CV-1 to CV-13 and CV-17 of `proposals/command-vocabulary-v1.md`, all as recommended.
The exact vocabulary is now `vocabulary/v1.md`. The change is in sections 3.4, 5.6, 6, 7, 8, 9, 10, 11 and 12.1.

Revision 2026-12-01 (network files): the owner accepted that the bridge pass and the edge token are one BEES
`tempus_edge` token, that the network file pins the bridges' and sentinels' certificates and names the producer key's
`kid`, and that adding a network takes two imports (a network file, then a pass). The layouts were written from
reasonable assumptions on the owner's instruction (NF-1 to NF-10 of `network-file/v1.md`, each open to change). The
change is in sections 2.7, 2.11, 4, 13, 14.6, 16 and 18.3, and in OI-6, OI-20 and OI-22.

Revision 2026-12-01 (host interface): the owner ruled that the Swift host and the Silica core exchange ETF messages. The
interface, written from reasonable assumptions on the owner's instruction (HI-1 to HI-12, each open to change), is
`host-interface/v1.md`. The change is in sections 2.4, 2.5 and 2.7, and in OI-7 and OI-19.

Revision 2026-12-01 (menus): menus and keyboard shortcuts written as reasonable suggestions on the owner's instruction
(`shell/menus-v1.md`, choices MS-1 to MS-7). The change is in section 13.1 and OI-7.

Revision 2026-12-01 (messages as calls): the owner ruled that a message is an ordinary TRUST `call` frame to
`tempus_message:deliver`, sent directly to the recipient and answered by a `result` frame (Option E,
`proposals/tempus-node-messages.md` section 0). It replaces the new `message` frame kinds (OM-1 and OM-2 overridden;
OM-3, OM-4 and the rest stand). The mark query also needs no BEES change (OI-3). The change is in sections 5.11, 14.5,
16 and 18, and in OI-3, OI-24 and OI-25.

Revision 2026-12-02 (BEES T9 merged): BEES merged T9 into `main` (d219c41, tag v0.1.3). `main` now holds everything the
viewer needs from BEES: the tuple-reading TRUST codec (OI-19), `dial(..., advertise:)` (OI-12), `callFrame(..., terms:)`
(5.10) and serving calls on an edge (OI-24). The test network builds from `main` (`testnet/README.md`).

Revision 2026-12-02 (toolchain and name): the test network builds with the latest Silica release, looked up at every
build, as requirement 2.9 says, instead of release `e53689e`, which `testnet/build.sh` had fixed. The application's name
and bundle identifier are placeholders (13.1.7). The first build with release `4fa260e` showed that T9 added a field
(`depth`, the node's term_depth_max) to BEES's node record; the test network's two role files now pass 6, as BEES's own
do. Then everything built and every check passed (OI-20).

Revision 2026-12-03 (owner rulings during phase 1): address arguments are positional `?a0=..&a1=..` (requirement 3.8);
a published name is a function of the module `viewer` (5.12); the viewer advertises `127.0.0.1:1` until it listens
(5.13); the mark query is the published name `tempus_mark` and its answers are never held (5.11, OI-3); request pacing
(5.9 and section 11, value lowered from the owner's 10,000 per second for the reason given in 5.9); the window layout
(13.1.1, OI-7) and where settings live (13.1.6, OI-7). Builds are signed with a self-signed development identity
(`tools/make_signing_cert.sh`) so Keychain access lasts across rebuilds; a shipped viewer needs a Developer ID (OI-12).

Revision 2026-12-03 (phase 2 begun): the spike of OI-23 ran: the Swift library's `TempusNode` runs inside the app,
listens, and joins the test network's gossip as an edge. Two BEES changes were found to be needed before messages can
be sent or received as section 18 requires (`proposals/bees-served-caller.md`): a serving node must tell the
application who called (18.2.3 to 18.2.5, 18.5.1, 18.5.5, 18.7.2), and a caller must be able to check the callee
before sending (18.1.2). The owner ruled that everything else is built meanwhile, with the wire off.

Wording: "must" is a requirement. "Should" is a strong preference that may be dropped with a reason. "The viewer" is
the new native application, not a web browser.

## 1. Purpose and scope

1. The TEMPUS viewer is a native macOS application, written in Silica, that a person uses to visit places on TEMPUS
   networks. It does not use HTTP or HTTPS.
2. It sends a request to a bridge. The reply is a list of commands. The viewer carries the commands out as native
   macOS controls.
3. It is a general tool. No first application is chosen. Test applications are written as needed.
4. Version 1 is for public networks, with admission as in section 4.
5. Version 1 runs on macOS only.
6. The viewer is also a TEMPUS node for messages (ruled 2026-11-24, OM-9 of the messages proposal): it sends a message
   to another node and receives messages from other nodes, directly, peer to peer. Section 18 holds the requirements.

### 1.1 Rulings carried over from the design document

- R1. The unit is a command, not a page.
- R2. One render may be built from more than one request. The frame size therefore does not limit a render.
- R3. No reply holds code. A command is data that selects a behaviour the viewer already has. No command carries a
  condition, loop, expression, template with logic or reference to code to load.

## 2. Architecture

1. The viewer is a Silica application designed to Silica principles: a root supervisor, a supervision tree of
   whatever depth suits, many actors each with one responsibility, and `cast` in preference to `call` wherever
   possible. Ruled 2026-11-30: an all-Swift viewer was considered and rejected, because supervision trees are vital
   to the design. The viewer's logic stays in Silica even though the wire and the window are Swift (requirement 2.7).
2. Windowing and drawing use SwiftUI (ruled 2026-11-24), not the older imperative, object-oriented approach of
   building and mutating views. Silica does not call SwiftUI directly. A Swift host
   exposes a C interface, and Silica reaches it by FFI through guarded worker actors (the pattern in
   `silica/trials/ffi_addition`).
3. The Swift host is a SwiftUI application. It owns the main thread and the run loop that SwiftUI starts. Its views
   are a function of state: a store of observable state holds the current display (tabs, regions, content). Silica
   casts commands to the host, the host changes that state on the main thread, and the views redraw from it. No
   code builds or edits a view directly. Where SwiftUI lacks a needed control, the host may wrap one native control
   inside SwiftUI, and each such wrapper must be listed in this document with its reason.
4. Events (clicks, keystrokes, window changes) travel from the Swift host into Silica without any call into the Silica
   runtime. The host pushes each event onto a queue in its C layer. A Silica FFI worker blocks in a C function that
   takes the next event from that queue, casts it to a supervised listener actor, and asks itself again. The host
   never waits for a reply. A failed listener must be restarted by its supervisor. (Shown by the OI-13 spike.)
   Every event and command is one ETF term, `{Tag, #{...}}` (ruled 2026-12-01); the messages, their keys and the C
   functions are defined in `host-interface/v1.md`.
5. Drawing travels the other way. A window actor casts a command to an FFI worker, which passes it to the host.
   Silica may also ask the host to open a new window or a new tab (OI-26, ruled 2026-11-30): it sends a command, the
   host changes its state, and SwiftUI opens the window or tab from that state. The person's own actions in the host
   (a menu item, a shortcut) do the same.
6. Network work must never freeze a window.
7. Networking, TLS 1.3 with X25519MLKEM768, Ed25519 and admission are provided by the Swift TEMPUS client library
   in `project-bees/example_tempus_clients/swift` (`TempusClient`), used as it is. It must not be copied into this
   project. It is a dependency, built from its own place. Bugs found in it are fixed there, in the BEES project.
   For bridge requests the viewer is an admitted edge and needs no new kind of token and no change to admission. For
   messages it is also a listening node (section 18): its one pass (a `tempus_edge` token) admits it to gossip too, and the
   library's node (the `TempusNode` module: listener, gossip stores, shuffle timers and join) runs in the Swift host. The
   viewer is not a client only.
   Silica actors drive it through the Swift host: a request actor posts a `request` command and the host, on a thread
   of its own, calls the library and pushes the outcome back as an event (2026-12-01, `host-interface/v1.md` HI-2; no FFI
   worker blocks on the network). The host keeps the networks' seeds; Silica never holds a private key (HI-3).
8. The viewer must be built from separate responsibilities at least along these lines (names are indicative):
   network store, key store, address parsing, request sending, reply checking, render assembly, tab, history, kept
   copies, window, event listening, refresh timers, and for messages (section 18): listener, gossip membership, message
   sending, message store, block list.
9. Toolchain (ruled 2026-11-24, replacing the earlier "latest link" wording): the viewer, the bridge, the TRUST nodes
   and the TEMPUS nodes of the test network are built with the compiler binaries published in the releases of the
   public Silica repository (https://github.com/Silica-Language-and-Compiler/silica/releases), not with a compiler from
   a local checkout. The latest release is the one to use unless a ruling says otherwise, and no version is pinned
   in this project. The release compiler does not carry the standard library units (`wire_etf`, `Supervisor`,
   `Carrier` and others), so a build also takes their sources from the public Silica repository at the commit named
   in the release's tag (the tag `compiler-<commit>`), never from an arbitrary local branch. (Ruled 2026-11-24, OI-18.
   The three units the two spikes borrowed were checked against the commit of release `e53689e` and are identical.)
   The Swift host builds with the installed Swift and the installed OpenSSL (4.1.0 or later, as
   BEES's `contract/what-is-required-to-use.md` requires).
10. When the root supervisor gives up (ruled 2026-11-30, from the OI-27 spike): Silica's `main` then returns on its
   thread while the window stays open with nothing behind it. The host must watch for that return. When it comes, the
   window must show a message saying that the viewer's core has stopped and cannot go on, with two choices: Restart and
   Stop. Restart starts the app again as a new process and ends this one; it must not start the Silica runtime a second
   time in the same process, which the spike showed leaves a process that cannot exit cleanly. Stop ends the app.
11. An actor whose work continues only through messages it sends itself, a self-cast or a `send_after` it re-arms, must
   be restarted after a supervisor replaces it, because a replaced actor receives no first message (ruled 2026-11-30,
   from the OI-27 spike). The method is left to the design; the spike used a timer actor (a pump) that kicks the
   event poller every 300 ms. In the viewer this covers at least the event poller (2.4), refresh timers (section 9)
   and the expiry warnings for passes.
12. The failure reporter, and any actor without a supervisor, must not send by registered name; it holds references and
   sends with plain `cast`, and must not send through an actor whose failure it is reporting (ruled 2026-11-30, from
   the OI-27 spike). `cast_registered` and `cast_dangerous_registered` raise `actor_not_found` in the sender when no
   live actor holds the name, as during a restart (Silica spec 20.3.1); a plain `cast` to a reference returns false.
13. Every buffer the Swift host's C layer returns to Silica must be allocated with `malloc` (Silica frees it), or be a
   null pointer with length 0 for no text; it must never be a constant or memory the host still uses (ruled
   2026-11-30, from the OI-27 spike).

## 3. Addresses and links

1. The only link scheme the viewer accepts is `tempus://`. Every other scheme must be refused, wherever it appears:
   in the address entry, in a command, in a pasted link, and in a request from the operating system.
2. The form is `tempus://host[:port]/name?arguments`.
3. The host is a domain name or an IP address, and both must work. It identifies one specific bridge. The viewer
   connects to that host and port, resolving a domain name in the Swift host (the library uses `getaddrinfo`). There
   is no discovery of other bridges in version 1.
4. `name` is a name that the network owner published. The application maps it to a function. Raw module and
   function names must not be accepted in an address. A name is 1 to 64 bytes of `a-z`, `0-9` and `_` (ruled
   2026-12-01, CV-17).
5. Arguments are byte strings (text) only (ruled 2026-11-24, OI-17). A whole number or true/false is written as text, so an address can be copied, sent and
   bookmarked.
6. An address names only the first request of a render. Later requests come from commands and need no text form.
7. The default port is 481, used when an address names none. It is a configuration value (section 11), not a constant.
8. Arguments are written `?a0=x&a1=y` (ruled 2026-12-03): the values in the order they appear are the arguments, the keys
   are labels only, and each value is percent-decoded. No arguments means no `?`.

## 4. Networks, keys and passes

1. The viewer may contact a host only for a network the person has added. A link to a host that belongs to no
   added network must produce a clear message that the network has not been added, and no connection is made.
2. Adding a network is a step in the viewer, and the person does it by importing a network file (`.tempusnet`), which
   the network owner publishes outside the network. The file is in the Erlang external term format (ETF), as BEES
   encodes everything, and never holds a private key. It holds the network's stable id, a label, the producer key and
   its `kid`, one or more bridges, and optionally sentinels; each bridge and sentinel with its host, port and TEMPUS
   certificate, which the viewer pins (BEES OQ-3). The person gives the network a name. The exact layout, the checks
   and what an update or a key rotation does are in `network-file/v1.md` (2026-12-01).
3. The viewer holds one Ed25519 key per network. Keys are made by the viewer, when the network file is imported. The one
   pass issued for that key serves both roles: bridge requests and, in section 18, gossip and receiving messages.
4. Admission is by a per-person pass: a BEES `tempus_edge` token whose `sub` is the viewer's key for that network
   (2026-12-01; a bridge admits an edge on that token, so no second token is needed). The viewer shows the public half
   of the key for that network, as hex text and as a key file (`.tempuskey`), so the person can send it to the network
   owner. The owner returns a pass file (`.tempuspass`) holding the token. The person imports it, and the viewer checks
   it against the network file before accepting it. No request is sent to a network until it has a pass.
   For now, passes are test-only: a test tool signs a pass for the viewer's own key with BEES's fixed test producer seed
   (requirement 4.9). No tool for issuing real passes is built in this phase, and the test passes must never be
   treated as real ones.
5. The pass lifetime is judged by the bridge on its own clock. The viewer must record each pass's expiry, warn the
   person before it expires, and say plainly when it has expired and offer the import step again.
6. Automatic renewal of a pass, a guest tier, and an open token endpoint are not in version 1. Networks that want
   public access publish the means of getting a pass outside the network.
7. Private keys must be stored in the macOS Keychain. One seed per network serves the key for requests and the key for
   messages and gossip; no second key is made.
8. State is separate for each network, with no exception.
9. Test passes (ruled 2026-11-24, replacing the earlier "fixed test key" mode). The viewer always uses the key it made
   and keeps in the Keychain, in test builds too. A pass for that key is made by a separate test-only tool, which
   signs it with BEES's fixed test producer seed, using the Swift client library's public calls (`tokenPayload` and
   `SigningKey.sign`), and writes it as a pass file (`network-file/v1.md` section 7). The viewer therefore holds no test key and no test switch. The tool must live outside the
   viewer's build, and a production build of the viewer must not contain it or the test producer seed. A check (as in
   BEES's `production-check`) must show that.

## 5. Requests

1. A request is made with `call` through a bridge, using the existing BEES protocol.
2. Every published name carries one of two marks: look-only or does-something. The mark is sent by the bridge. The
   decision is made in a TRUST node behind the bridge, not in the bridge. The bridge never decides it. (How and when
   the mark reaches the viewer relative to a request is open: OI-3.)
3. A link from outside the viewer (pasted, from another application) may open only a look-only name. A
   does-something name must refuse to run from an outside link, and runs only when the person acts inside the
   viewer, for example by pressing a button.
4. Only look-only requests may be sent automatically, refreshed on a timer, or kept for reuse.
5. A command may name requests only on its own network.
6. A form sends its fields as one flat list of byte strings: the submit request's own arguments, then each field's
   name and value, in the order of the form (a tick box is `true` or `false` as text, a number is its digits). The function must treat them as
   untrusted input.
7. A refusal, a failed function and a timeout look the same to the client. The viewer must show one message,
   "could not be fetched", in the region that was waiting. A function that ran and wants to report a problem does so
   by returning display commands.
8. One request per connection (OI-5, ruled 2026-11-30: no connection reuse for now). The viewer must work with a new
   connection, handshake and admission for every request.
9. The viewer must slow down by itself when it is refused, and must not exceed the limits in section 11 (ruled
   2026-12-03). All tabs on one network share one pace (12.4): at most the configured requests per second and requests
   in flight per network. A BEES bridge refuses by closing the connection with no reply, so a refusal looks like any
   other failure, and every refusal or failure raises the key's score at the bridge; above the bridge's score limit the
   key is refused until its pass expires. So the viewer backs off after every failed request on that network (1 s, then
   doubling to 60 s, sending one request at a time until one succeeds; a success resets it), and it stays under the
   bridge's bounds rather than finding them by being
   refused. The owner asked for 10,000 requests per second, or lower if that raised issues; it does (the test network's
   bridge allows 2 requests in flight per key and a score limit of 5, and a trial bridge of BEES's allows 20 per hour),
   so the starting values are 10 per second and 2 in flight. A network's real bounds are not in the network file yet.
10. Request arguments are one list of byte strings (ruled 2026-11-24, OI-17), which is what a TRUST export's single
    element type allows (`args string`). The Swift `callFrame` takes whole numbers only (`args: [Int64]`) and must be
    updated, in `project-bees`, to carry byte strings. The Silica client's frame builder and the bridge's reading of
    arguments must be checked to agree, with the BEES conformance goldens extended to cover them.
11. Mark query (ruled 2026-11-24, OI-3). Before sending a request that came from an outside link, the viewer first
    asks the bridge for the mark of the name and sends the real request only if the answer is look-only. If the
    bridge's answer is does-something, is missing, or cannot be read, the viewer refuses the link and says why. The
    query is one request and counts against the person's allowance. The bridge answers it from the decision of its
    TRUST node. The query needs no BEES change (ruled 2026-12-01): it is an ordinary `call` of a published name that
    the bridge routes to the deciding TRUST node, as the test network does (`mark`, one argument, the name; the answer
    the atom `look_only` or `does_something`; an unknown name fails). The name and form every network must publish are
    this project's to write down, beside the vocabulary. Ruled 2026-12-03: every network publishes it as `tempus_mark`
    (module `viewer`, requirement 5.12), one argument, the name; and the viewer never holds an answer: each outside
    link asks again.
12. An address's name is called as the function of the same name in the module `viewer` on the bridge (ruled
    2026-12-03). Every network publishes its names there.
13. When it dials, the viewer advertises `127.0.0.1:1` until it listens for messages (section 18), and then the
    listener's address (ruled 2026-12-03). Every TEMPUS peer must advertise one (BEES OQ-15).

## 6. Replies and the command vocabulary

1. A reply is a list of commands, carried out in the order given.
2. A command is a tagged tuple of two elements: an atom that says which command it is, and one map that holds its
   values, for example `{heading, #{into => <<"main">>, level => 1, text => <<"Nodes">>}}` (ruled 2026-11-24, OI-16;
   a mixed list of commands cannot be a list of bare maps in Silica). Each command has a stated set of keys in its
   map. A new optional key may be added to the map without breaking an old reader. A reader must not depend on the
   order of the keys in a map.
3. Names of commands and keys come from a fixed list with a version number, known to the viewer and to every
   program that builds or checks a reply. Everything an author supplies (text, region names, field names, addresses)
   is a byte string.
4. A reply states the vocabulary version it uses, as its first command (ruled 2026-12-01, CV-1). The vocabulary, its
   version and the conformance set (section 14.1) live in this project. Servers that build replies take them from
   here. Version 1 is defined exactly, tag by tag and key by key, in `vocabulary/v1.md` (ruled 2026-12-01); where
   this section and that document differ, that document holds.
5. Version 1 commands, as three levels, all required:
   - Level 1, text and action:
     - regions: make a named region inside another, clear, remove, replace the content of a region (by a reply tied
       to the region, section 7; there is no separate replace command);
     - content: heading, paragraph, list and list item, quotation, preformatted text, a rule;
     - inline text: plain, emphasis, strong emphasis, code, link;
     - things the person acts on: link (go to an address), button (send a request), form with text fields, choice
       fields and tick boxes, and a submit action. The request of a button or form may name a region for its reply;
       without one the reply starts a new render (ruled 2026-12-01, CV-5);
     - about the render: set the title, state the language, state the vocabulary version, say how long what was
       displayed may be kept.
   - Level 2: image, with a required text description. Images arrive in parts (section 8).
   - Level 3: table, with plain-text cells. A long table is paged by replacing a region with each page; there is
     no command that appends rows (ruled 2026-12-01, CV-4).
6. Content is placed by adding to the end of a region or by replacing a whole region. Editing in place and inserting
   at a position are not in version 1.
7. Behaviours a command may trigger in version 1: send a request for commands and carry out the reply; go to an
   address when the person follows a link; send a request again after a time (section 9). A `cast` request is not in
   version 1. There is no automatic move to another address (`goto`) in version 1 (ruled 2026-12-01, CV-7). A link
   holds a full `tempus://` address, never a relative one; a link to another added network is treated as an outside
   link (5.3, 5.11) (ruled 2026-12-01, CV-6).
8. Not in version 1: audio, video, a subscription, stored values, and anything that acts on the person's machine
   (copy to clipboard, save a file, notification, launching another application).
9. Appearance: commands say what a thing is. The viewer alone chooses fonts, colours and layout and follows the
   system's light and dark settings. A few hints (important, warning, success) are planned for a later version
   and are not part of version 1.

### 6.1 Checking a reply

1. Before anything is drawn or carried out, the viewer must decode the reply with bounds applied during decoding
   and check every command against the vocabulary and the limits in section 11. Terms that are not data (process
   identifiers, functions, references) must be refused.
2. A reply that fails the checks of `vocabulary/v1.md` section 3 is refused whole: one that is not a list of tagged
   commands, holds a term that is not data, passes a limit, states no version or a newer one, holds an unknown action
   command, or (if tied to a region) touches a region outside its own. Any other fault in a known command refuses that
   command only, with a visible note (ruled 2026-12-01, CV-9, CV-10).
3. Unknown things (an unknown command whose map has the key `into` is a display command; any other is an action
   command; ruled 2026-12-01, CV-2):
   - an unknown action command, or a reply whose version is newer than the viewer's: refuse the whole reply and
     tell the person the page needs a newer viewer;
   - an unknown display command: use the fallback the author supplied, otherwise skip it with a visible note that
     something was left out.
4. A command that lacks required accessibility information (section 10) is refused, with a visible note in its place
   (ruled 2026-12-01, CV-8).

## 7. Assembling a render

1. A first reply may display a frame of named regions and name the further requests to send to fill them.
2. A reply to a request tied to a region may apply only inside that region. When it is accepted the viewer empties the
   region and then carries out its commands (ruled 2026-12-01, CV-3). A reply that names a region outside its own is
   refused whole (CV-10).
3. Each region appears as its reply arrives. A region still waiting shows a "loading" mark. A region that failed
   shows "could not be fetched" with a "try again" control.
4. There is no automatic retry of a failed region.
5. When two replies target one region, the reply to the latest request wins.
6. The viewer keeps the current display and its named regions. Commands act on that state. It lasts until the
   viewer goes to another address in that tab.
7. The number of automatic requests for one render and the number of parts loading at once are bounded
   (section 11).

## 8. Images

1. An image has a required text description.
2. An image larger than one frame is requested in parts: a stated range of a named object, repeated until complete.
   The image command names the request for its parts, and the viewer adds the offset and length as text arguments;
   a part reply is one binary. A small image may come whole in the command. Only PNG and JPEG are shown (ruled
   2026-12-01, CV-11; `vocabulary/v1.md` section 6).
3. A total size cap applies. Above it the viewer shows a "too large" mark instead of the image.
4. One part is at most 131000 bytes by default (configurable, section 11), the largest that fits one frame with the
   reply around it. The viewer fetches the parts of an image one or two at a time, never more, because the bridge
   refuses a peer with 3 or more connections at once (OI-9, ruled 2026-11-30).

## 9. Timed refresh

1. A command may ask the viewer to send a stated look-only request again for a region after a stated time.
2. The viewer enforces a minimum interval (section 11): a shorter interval is raised to the minimum (ruled 2026-12-01,
   CV-12).
3. A region that contains a field the person has edited must never be refreshed.
4. Each refresh is a request and counts against the person's allowance at the bridge.

## 10. Accessibility

1. An image without a text description, and a form field or button without a label, are refused with a visible note
   in their place (ruled 2026-12-01, CV-8).
2. A render states its language. If its first reply states none, the render is shown, the system language is assumed,
   and the details panel says so (ruled 2026-12-01, CV-8).
3. Commands map to the standard SwiftUI controls (which are macOS controls underneath) so that VoiceOver, keyboard navigation, dark mode and system text
   size work without effort from the author. The viewer must pass the text descriptions and labels to the
   operating system's accessibility interface.
4. The person must be able to select and copy displayed text with the standard macOS shortcut. This is a feature
   of the text controls and is not a command.

## 11. Limits (all configurable)

Every limit in this table must be a configuration value, not a constant in the code. These are the starting values.

| Limit | Starting value |
|---|---|
| Commands in one reply | 2,000 |
| Nesting depth of a screen | 32 |
| Length of one text value | 64 KB |
| Total image size | 5 MB |
| Minimum timed-refresh interval | 5 seconds |
| Automatic requests for one render | 20 |
| Parts loading at once per tab | 4 |
| Default port | 481 |
| Longest time a reply may be kept | 86,400 seconds (a longer stated time is treated as this; CV-13) |
| Length of a name (region, field, choice value, request) | 1 to 64 bytes (CV-17) |
| Message payload and reply body (`b`) | 16,384 bytes (the protocol ceiling; a lower value may be configured) |
| Message topic | 1 to 32 bytes (protocol bounds; fixed) |
| Messages accepted per sender per minute | 10 |
| Stored messages | 1,000 (oldest dropped) |
| Listening port | fixed, configurable (no starting value ruled: OI-23; the build uses 24481 as a placeholder) |
| Requests per second, per network (all tabs) | 10 (requirement 5.9) |
| Requests in flight, per network (all tabs) | 2 (requirement 5.9) |
| Back-off after a failed request | 1 s, doubling to 60 s; reset by a success (requirement 5.9) |

The viewer must check these against the configuration at the point of use. There is no limit on the number of tabs for now (ruled 2026-11-24). The messaging limits above are node-wide or per-sender limits of the viewer's own; the node-wide
bounds of the library (messages handled at once, messages per interval) are start values of the library and are also
configurable.

## 12. Keeping, history and tabs

1. A reply may be kept only if it holds display commands only, only for the time its commands state, and only for a
   look-only request. With no statement, nothing is kept. The longest time is a limit of section 11 (CV-13). A kept copy never re-runs an action.
2. When the network cannot be reached, the viewer may show a kept copy, clearly marked as old.
3. Each tab has its own display, history and regions. History offers Back and Forward. Back uses a kept copy where
   one is allowed and otherwise asks the node again. A form is not restored. An action is never repeated by going
   back.
4. Version 1 has tabs. All tabs on one network share one key and one allowance at the bridge, so the viewer must
   count requests across tabs and slow down together.
5. There are no stored values in version 1 (no cookie-like feature). A node identifies the person by their key.

## 13. What the window shows

1. The window always shows the name the person gave the network and the host.
2. A details panel shows the fingerprint of the network's producer key (16 bytes of its SHA-512 in hex,
   `network-file/v1.md` section 6).
3. The viewer does not show which bridge answered, because the host names one bridge.
4. Pass expiry (section 4) is visible in the network list, with "needs a pass" for a network that has none yet.

### 13.1 Application shell (ruled 2026-11-24)

Version 1 includes, as standard Mac behaviour:

1. An address bar to type or paste a `tempus://` address, with the network name and host beside it, and tabs in the
   system window tab bar. There is no cap on the number of tabs for now. Layout (ruled 2026-12-03, OI-7): the address
   field and network label in the toolbar; the details panel (13.2) a right-hand inspector shown and hidden from the
   View menu; the sidebar for messages (item 5) comes with section 18.
2. A network list window to add a network by importing a file, name it, and see key fingerprints and pass expiry.
3. The menu bar and keyboard shortcuts (new tab, close tab, reload, back, forward, copy).
4. Find in page: a search of the text of the current screen.
5. A messages view (section 18.5), reached from the sidebar of the application window or its tab bar, with a badge showing the
   number of unread messages. There are no system notifications.
6. Settings: per network, receiving messages on or off (off by default), accepted sender types, the listening port, the
   advertised address, the rate and the stored cap (section 18.6). Ruled 2026-12-03 (OI-7): settings of one network
   are in the network list window, beside that network; viewer-wide settings (the limits of section 11) are in the
   standard Settings window (Command-comma).

The menus, shortcut keys, page keys and context menus are in `shell/menus-v1.md` (2026-12-01, suggestions MS-1 to
MS-7, open to change).

7. Name and identifier (placeholders, owner 2026-12-02; to be replaced before release): the application is called
   "TEMPUS Viewer", its bundle identifier is `com.example.tempus-viewer`, and its Keychain items use that identifier
   as their service. The document types `.tempusnet`, `.tempuskey` and `.tempuspass` use identifiers under it
   (`com.example.tempus-viewer.network`, `.key`, `.pass`). Each appears once in the build settings, so it is changed in
   one place. Changing the bundle identifier or the Keychain service after keys exist leaves those keys behind.

## 14. Verification

1. **Conformance set.** From the start there is a fixed set of example replies with their expected results: valid
   replies, unknown commands, version mismatches, oversized text, too many commands, excess nesting, missing
   descriptions and labels, and non-data terms. Every implementation of the checker is tested against it.
2. **Golden trials.** The parts that do not draw (address parsing, reply checking, region assembly, tab and history
   logic, limit handling, pass expiry) are tested in the Silica trial style, with `.scout` golden outputs.
3. **Window checks.** The window itself is checked by hand, with a written checklist.
4. **Command-line trial, first.** Before the window is built, a small program sends a request to one bridge, checks
   the commands and prints what it would display and do. It also measures the time of real requests, one at a time
   and several in turn, and of image parts. Its numbers decide connection reuse (section 5.8) and the part size
   (section 8.4).
5. **Messages.** The conformance vectors of the messages proposal (`proposals/tempus-node-messages.md` section 0) are run against the
   library reader the viewer uses. The accept rules, block list, rate and stored cap are tested as golden trials. See 18.9.
6. **Test network.** The viewer, the command-line trial and the window checks run against a test network built
   from BEES and the Silica compiler: one bridge, several TRUST nodes and several TEMPUS nodes. The TRUST nodes
   export the functions that return commands, and one of them decides each published name's mark (requirement
   5.2). The bridge's configuration is compiled in for now, as BEES does today, so changing a token, a whitelist
   entry or a permission means a rebuild. The network uses BEES's test-only keys and passes (requirement 4.4), and the viewer's own key is given a pass by the test-only tool
   (requirements 4.9 and 18.3). The
   model for it is `project-bees/trials/c3_tempus_bridge` (a TRUST node, two bridges, and clients).

## 15. Open items (not requirements)

These were not ruled and must be decided before or during the build.

- OI-1. RULED 2026-11-24: the default port is 481 (requirement 3.7).
- OI-2. (Narrowed 2026-11-24.) The first network to test against is the test network of requirement 14.5. A real
  network is still open.
- OI-3. RULED 2026-11-24: the bridge sends the mark, a non-bridge TRUST node decides it, and the viewer asks the
  bridge first (requirement 5.11). The options considered were: ask the bridge first (chosen), a list read when a
  network is added, and the bridge refusing by itself. RULED 2026-12-01: not BEES work. BEES has no mark query and
  needs none (rechecked at `origin/main` 1386da9 and `bees_gen` aa58745): the query is an ordinary published name, which
  the test network already serves (its bridge exports `mark` as an alias of `mark_of` on the authority node, checked by
  `run_all.py`). RULED 2026-12-03: every network publishes the query as `viewer:tempus_mark/1` (a namespaced name, so it
  cannot clash with a network's own names; the test network's bridge now exports it under that name), and the viewer
  never holds an answer (requirement 5.11).
- OI-4. RULED 2026-11-24 (changed the same day): no cap on tabs for now. The earlier cap of 8 is removed. All tabs on one
  network still share one allowance at the bridge (requirement 12.4), and with no cap that shared counting and the
  viewer's own slowing down are the only protection. A cap may be added if the timing trial shows the bridge's
  limits are reached by ordinary use. The bridge's limits were designed for programs, not people clicking.
- OI-5. RULED 2026-11-30: no, for now. A bridge keeps answering one call per connection (requirement 5.8). The question
  may be reopened later; the measurements below are kept for that. Was: whether the bridge may keep a connection open for
  several calls from one admitted peer, decided after the trial in section 14.4.
  Measured 2026-11-24 (testnet/README.md "Timing trial", testnet/results/timing-20261124.md; loopback, not a ruling): a full
  request is about 11 ms, of which connect + TLS + admission is 4.3 ms (38 percent; it is CPU); the call itself is the rest.
  The client waits 5 round trips before it can send the call (TCP 1, TLS 1, admission 3) and 1 more for the call, so on a real path
  one call per connection costs 6 round trips against 1 with reuse (at 100 ms RTT: 600 ms against 100 ms). The measured advice is to
  allow reuse; the owner decides. The bridge as built also refuses at 3 or more connections at once.
- OI-6. (Narrowed 2026-11-24: passes are BEES's test-only ones for now, and no issuing tool is built.) RULED 2026-11-24:
  a file in ETF, with no private key (requirement 4.2). WRITTEN 2026-12-01: `network-file/v1.md`, three files (network,
  key, pass) from assumptions NF-1 to NF-10, made on the owner's instruction and open to change. No pasteable code in
  version 1 except the key as hex. Still open: a tool for real network owners to make pass files.
- OI-16. RULED 2026-11-24: a command is a tagged tuple carrying one map (requirement 6.2). Found by the test network
  (`testnet/experiments/etf-commands`): a command cannot be a bare map in Silica, because a sum may hold at most one
  record variant (error E2404). Stock Erlang decodes the tagged form.
- OI-17. RULED 2026-11-24: all arguments are byte strings (requirements 3.5, 5.6 and 5.10). Found by the test network: a TRUST
  export declares `args <ElemType>`, one element type for the whole argument list, so the bridge's MFA table cannot
  type mixed arguments. A number or true/false is written as text and the function reads it; a form is a flat list
  of alternating names and values. No change to BEES's MFA table is needed. (FIXED 2026-12-01 in `swift-extension-fixes` (f81d7fb), merged into `main` as PR #6 (12c4fe8, tag v0.1.2), and in
  `tempus-t9-calls` (786bee2, built and run on the Mac 2026-12-01), which merges it with T9; T9 merged into `main` 2026-12-02 (d219c41, tag v0.1.3; `main` cfbade3, tag v0.1.4, has the same Swift library as 786bee2): PR #6 had `callFrame(..., args: [Term])`; T9 renames it
  `callFrame(..., terms: [Term])` and keeps `args:` for integers only, so the viewer writes `terms:`.) The Swift `callFrame` still has to
  take byte strings.
- OI-18. RULED 2026-11-24: accepted (requirement 2.9). The release compiler's binaries do not carry the standard
  library units; their sources are taken from the Silica repository at the release tag's commit.
- OI-19. FOUND 2026-11-24 by the first test-network slice: every command is a tuple (requirement 6.2), and BEES's example
  clients cannot decode tuples. The Python client returned `refused ... bad_tag` for a good result frame. The Swift
  library, which the viewer uses in place (requirement 2.7), has a `Term` type with no tuple case, and its comment at
  `Frames.swift:270` says a frame with a tuple is refused and its bytes are kept in the `Outcome` (read in the source,
  not run). The viewer therefore needs the Swift library's ETF reader to decode tuples, which is a fix or extension
  made in BEES, in place. Until then the viewer can take the raw bytes from the `Outcome` and decode them itself.
  Rechecked 2026-11-30: still true on disk and at `origin/main` e3ffc7d (`ETF.swift` refuses tags 104 and 105 with
  `bad_tag`). FIXED 2026-12-01 in `swift-extension-fixes` (f81d7fb), merged into `main` as PR #6 (12c4fe8, tag v0.1.2), and in
  `tempus-t9-calls` (786bee2, built and run on the Mac 2026-12-01), which merges it with T9; T9 merged into `main` 2026-12-02 (d219c41, tag v0.1.3; `main` cfbade3, tag v0.1.4, has the same Swift library as 786bee2): on `main` TRUST
  frames are read in the codec's `.trust` profile (tuples, floats, nesting to 128). Checked 2026-12-01 with the Swift
  library of `tempus-t9-calls` (786bee2, the same library as `main` cfbade3): all 60 test-network replies and pages, all image parts (up to 131000 bytes) and every
  conformance case read inside a `result` frame (only `pid_in_reply` and `improper_list` are refused by the codec, which
  is their verdict anyway), each value re-encodes to the reply's own bytes, and the library's tests pass (553, 302, model
  check 2860). PR #6 alone (12c4fe8) was not enough: there `readAny` still read TRUST frames with a nesting limit of 6, which
  refused every test-network reply but the smallest (run 2026-12-01); T9 fixed that. Before: still true at `origin/main` 1386da9 and at `bees_gen` aa58745 (which holds the merged
  `tempus-extension-nodes`), and on every other branch and worktree of the checkout. Since 2026-12-01 the host's messages to and from the core are tagged tuples too (`host-interface/v1.md`),
  so the host needs a tuple-capable ETF codec for that as well.
- OI-11. CLOSED 2026-11-30: not needed. It asked whether the Silica TCP carrier resolves domain names; requirement 3.3 puts
  resolution in the Swift host, and Silica code does not dial.
- OI-14. RULED 2026-11-24: the latest macOS version only. The build machine's SDK is macOS 26. Older versions are not
  supported, and the document need not describe their differences.
- OI-15. Answered by reading the macOS 26 SDK's SwiftUI interface on 2026-11-24 (symbols present only; none was run
  yet, so each row is confirmed by the first spike). Plan, with no wrapped native control assumed:
  - Tables: SwiftUI `Table`.
  - Find in page: SwiftUI `findNavigator(isPresented:)`; whether it searches custom views, and not only text
    editors, is to be confirmed.
  - Selecting and copying text: `textSelection(_:)` per text element. Selection across several elements is not
    assumed. If it is wanted, a read-only `TextEditor` over attributed text is the fallback.
  - Tabs: RULED 2026-11-24: the system window tab bar, so the person keeps the standard Mac behaviour (drag a tab
    out to its own window, merge windows, the Window menu). With no cap, no wrapped control is needed
    for tabs. The state of each tab stays in the app's state store, keyed by the window, so a tab dragged to a new
    window keeps its display and history. The spike must show that this holds.
  - Menus and shortcuts: SwiftUI `commands`.
  Any control that the spike shows SwiftUI cannot supply is added to requirement 2.3's list of wrappers.
- OI-12. ANSWERED 2026-11-24 by the spike in `spikes/oi-12`: yes. Security.framework has no Ed25519 key type, so the
  key is kept as its 32-byte seed in a generic password item, and the library builds its identity and certificate
  from the seed in memory. Shown: the seed round-trips through the Keychain, CryptoKit and OpenSSL agree on the key,
  and a real TLS 1.3 handshake and admission succeed with the Keychain-held key. Still open: whether to use the
  file-based login keychain (worked) or the data-protection keychain (refused for an unsigned build, -34018), which
  depends on code signing; and access from a rebuilt or re-signed binary, untested. Also found: the library's
  `dial` requires the dialer to carry an advertised `host:port` (FIXED 2026-12-01 in `swift-extension-fixes` (f81d7fb), merged into `main` as PR #6 (12c4fe8, tag v0.1.2), and in
  `tempus-t9-calls` (786bee2, built and run on the Mac 2026-12-01), which merges it with T9; T9 merged into `main` 2026-12-02 (d219c41, tag v0.1.3; `main` cfbade3, tag v0.1.4, has the same Swift library as 786bee2):
  `dial(..., advertise:)`; before, still so at `origin/main` 1386da9 and
  `bees_gen` aa58745: `Connection.swift` `dial` returns `unreachable` when `identity.addr` is missing), and a test pass for the viewer's own key can be made
  from the library's public calls, which is how requirement 4.9 now works. Since the messages ruling this matters for the
  listener as well: the viewer's advertised `host:port` is what other nodes dial (section 18.4).
- OI-13. ANSWERED 2026-11-24 by the spike in `spikes/oi-13`: yes. The Silica program's entry symbol is `main`
  (no underscore), so it links into a Swift executable and runs on a thread the host creates, while a SwiftUI
  application keeps the main thread. Events reach Silica through a blocking FFI worker that reads a C queue (no call
  into the runtime is needed), and commands reach Swift through an FFI worker that calls a C function, which calls
  a Swift handler. 200 round trips through three actors and two FFI workers: median 0.158 ms, maximum 1.6 ms. A
  burst of 5000 events came back complete and in order. Not yet shown: a real mouse click, a failing actor being
  restarted inside the embedded process, and an orderly shutdown. Silica's fault handler takes every fatal signal
  and exits with 70, so macOS writes no crash report (the spike's README lists the details).
- OI-7. RULED in part 2026-11-24: the application shell is in section 13.1. Still open: the exact menus and
  shortcut keys, and the window layout. The tests for the Swift C interface are defined in `host-interface/v1.md`
  section 10 (2026-12-01). The menus and shortcut keys are written in `shell/menus-v1.md` (2026-12-01). RULED
  2026-12-03: the window layout (requirement 13.1.1) and where settings live (13.1.6).
- OI-8. SETTLED 2026-11-24: the scheme is `tempus` and is the only link type allowed.
- OI-9. The total image cap of 5 MB is accepted as a configurable starting value. The size of the part waits for the
  timing trial. The test network shows that the largest
  part that fits one frame is about 131000 bytes, not 131072.
  Measured 2026-11-24 (testnet/README.md "Timing trial"; loopback, not a ruling): a request costs about 11 ms fixed and about
  0.1 ms per KB more; a 16 KB part takes 13.4 ms, 65 KB 18.2 ms, 131000 B 25.7 ms; the 234 KB image takes 49 ms in 2 parts. The
  measured advice is to keep 131000 bytes as the default and to fetch parts one or two at a time, because the bridge as built
  refuses at 3 or more connections at once. RULED 2026-11-30: the advice is accepted (requirement 8.4).
- OI-10. RULED 2026-11-24: they live in this project (requirement 6.4).

- OI-20. NARROWED 2026-11-30 (it said BEES has no real clock for nodes; it has). A BEES node built without the test unit
  (`driven: false`) has a clock actor that reads the system clock at start and every `clock_read_ms` (BEES
  `development-plan/tempus-design.md` sections 4 and 10, `src/tempus/bees_tempus_node.part`), so on a real network the
  viewer's pass (its edge token) is judged by real time. Only an externally driven test node takes its time from
  `clock` frames. What remains is the test network: its nodes are externally driven, their clock is fixed at 1500, and
  their tokens are valid from 1000 to 2000 or 3000 and at no real time (testnet/README.md). BEES has no real-clock fixture
  token for a sentinel or a bridge (only token 14, an edge). So the viewer's pass for the test
  network must be valid at 1500, and the viewer's `TempusNode`, which reads the real clock, would judge the test nodes'
  tokens expired. One of these is needed: real-clock tokens for the test network (new fixtures for a sentinel and a
  bridge, and a change to the bridge's token 13), or a test-only clock in the viewer that must not appear in a production
  build. Not tried. Since 2026-12-01 this also blocks importing a test pass: `network-file/v1.md` section 7 refuses a pass
  whose `exp` is past by the system clock, and a pass valid at 1500 is past.
  RULED 2026-12-01: the test network's tokens are valid for 2026 to 2046 (2026-01-01 to 2047-01-01, real times), written by
  `testnet/nodes/tempus_ids.py` from BEES's own tool, and the nodes' fixed test clock is 2026-12-01
  (`testnet/nodes/testnet_time.py`). The viewer's real clock judges the nodes' tokens valid, the nodes judge the viewer's
  pass at their clock, and the viewer needs no test clock. The viewer's test pass must be valid from no later than
  2026-12-01. Rebuilt and run 2026-12-02 with Silica release `4fa260e` and BEES `main` cfbade3 (`testnet/run_all.sh`):
  93 of 93 bridge calls, 50 of 50 TEMPUS node checks (the expired and not-yet-valid fixtures among them), `out/` unchanged.
- OI-21. OPEN (spike 2026-12-03: the node listened on loopback; the firewall is off on the build Mac, so the prompt was
  not seen): the macOS firewall and the incoming-connection prompt, and the entitlements (App Sandbox network server
  entitlement, code signing) that a listening app needs. OM-17 says macOS asks the person to allow incoming connections; none of
  this has been tried. It needs a spike like OI-12 and OI-13, and depends on how the app is signed (OI-12).
- OI-22. NARROWED 2026-12-01: the edge token is the pass, one `tempus_edge` token and one pass file (requirement 4.4,
  `network-file/v1.md`). Still OPEN: how the viewer gets an edge token in a real network. For now a test tool signs it (requirement 18.3). A real
  network owner has no tool for it (the same gap as for passes, OI-6), and the form in which the person sends the key and
  receives the token, and the token's lifetime, are not decided.
- OI-23. NARROWED 2026-12-03 by the spike of phase 2 (`viewer/app/Sources/TempusViewer/Gossip.swift`): the host owns one
  `TempusNode` per network; its events arrive on the node's queue and are recorded at once; it joined the test
  network's gossip through the sentinel and stopped with the app. Still open: the default port (24481 is a
  placeholder), following the LAN address when the network changes, and sleep and wake. Was: use of the Swift library's `TempusNode` inside the app. Since BEES commit e3ffc7d (2026-11-24) the gossip
  peer is no longer in `TempusClient`: it is the `TempusNode` class, with `start()`, `stop()`, `replaceToken`, its own
  serial dispatch queue and a thread per connection, and it reports through a `NodeEvent` callback that must return
  quickly. Still open: how those calls are reached from Silica's FFI workers, how the events reach the event queue
  of requirement 2.4, how its threads and the shuffle timers fit with the SwiftUI main thread, the default fixed port, how the LAN address is found and kept up to date when the machine's network
  changes, and what happens at sleep and wake. Not tried.
- OI-24. NARROWED 2026-12-01 by the ruling for Option E (`proposals/tempus-node-messages.md` section 0): no new frame
  kinds. What it needed: `callFrame` with byte-string arguments (requirement 5.10), and a way for the viewer's `TempusNode`
  to answer an admitted peer's `call`. Both exist in `swift-extension-fixes` (f81d7fb), merged into `main` as PR #6 (12c4fe8, tag v0.1.2), and in
  `tempus-t9-calls` (786bee2, built and run on the Mac 2026-12-01), which merges it with T9; T9 merged into `main` 2026-12-02 (d219c41, tag v0.1.3; `main` cfbade3, tag v0.1.4, has the same Swift library as 786bee2): BEES milestone T9 (rulings OQ-26, NQ-24 to
  NQ-29) lets a node with the edge role serve calls from a table of exports (`Serving`, `Serve.swift`), judged as a bridge
  judges them, and call a peer (`TempusNode.call`); the Silica node gets the same (`bees_tempus_serve.part`). So the viewer
  serves `tempus_message:deliver/2`, and no separate hook is needed. Consequences: only a peer admitted as an edge may call
  an edge (NQ-26), so a message comes only from an edge; a serving node must set `term_depth_max` (no default when serving;
  a message's `call` nests only 3 deep, so the viewer sets 16, which leaves room). T9 (Swift and Silica sides) was built
  and run on the Mac on 2026-12-01 (33 trial leaves with no diff; every extension's tests pass; BEES
  `development-plan/tempus-progress.md`). Before T9, `main` (12c4fe8) still refused every call
  ("call and cast are served by a bridge only"). Still not
  settled: the node-wide bounds the viewer passes in `Serving`.
- OI-25. OPEN: changes to the test network so a node can message the viewer: an edge token for the viewer's key, and checks of
  both directions. Since Option E (2026-12-01) the sender can be BEES's Python example client, which already builds and dials
  `call` frames, and the receiver the viewer sends to can be a Python or Swift `Listener`; the Silica-built edges cannot
  receive messages without the hook of OI-24 in the Silica node part. The viewer's listener must
  be reachable from the test network's nodes on the same machine (loopback or the LAN address), which also needs OI-23.
- OI-26. RULED 2026-11-30: yes (requirement 2.5). Was: whether Silica may ask for a new window or tab. The Swift host starts first: it owns the
  main thread, SwiftUI's `WindowGroup` opens the first window, and the host starts the Silica runtime on a thread of its own
  (requirement 2.3; the OI-13 spike, `App.swift`). Silica decides what a window shows (requirements 2.3 to 2.5). Not decided:
  whether a Silica actor may cast a command that makes the host open a window or a tab (through host state and SwiftUI's
  `openWindow`), or whether only the person's actions in the host do so.
- OI-27. ANSWERED 2026-11-30 by the spike in `spikes/oi-27`: yes. The app's own root supervisor (one_for_one, 5 restarts in
  60 s) restarted the listener and the window (division by zero) and the poller and the poster (a null write in C, a
  guarded `:foreign_fault`) while the SwiftUI window ran; events flowed again within about 25 ms (the poller, 128 ms), a
  sibling kept its state, and 5000 events after the restarts were all answered in order. The event already queued behind
  the failing message is lost with the actor; events still in the C queue are not. Findings that the viewer's design must
  take in (all ruled 2026-11-30):
  - A restarted actor gets no message (Silica has no start hook). RULED 2026-11-30: requirement 2.11.
  - Sending by name raises `actor_not_found` while the name is empty, as during a restart. RULED 2026-11-30:
    requirement 2.12.
  - When the root supervisor reaches its restart cap, Silica's `main` returns and the SwiftUI window stays open with
    nothing behind it. Starting the runtime a second time in the same process runs, but the process then aborts in the
    runtime's exit-time report drain. RULED 2026-11-30: requirement 2.10 (a message with Restart, as a new process, and
    Stop).
  - The runtime frees the text a C wrapper returns. RULED 2026-11-30: requirement 2.13.
- OI-28. FOUND 2026-12-01 (read in Silica's `compiler/design_documents/transport_serialization_design.md` 4.3 and 4.4 at the
  release commit e53689e; not run): Silica's typed `decode((:etf), ...)` returns `(:rejected, reason)` naming the first
  failed check and never returns partial data. An unknown command tag is `:bad_variant` (or `:unknown_atom` if the program
  has no atom of that name; Silica never creates atoms), an unknown map key is `:unknown_field`, a missing key
  `:missing_field`, a wrong wire type `:bad_tag`. So the core cannot check replies by decoding them into a vocabulary type:
  the rules for unknown display commands and unknown keys (`vocabulary/v1.md` 2.3 and 4), refusing one command only (3),
  and optional keys from authors not in Silica would all become a refused reply. The same holds for the network files'
  unknown keys and optional keys (`network-file/v1.md` 3.4, 4). Recommended (not ruled): the core's reply checker and
  network-file reader walk the ETF bytes structurally (`byte_at`, `byte_slice`), reading atoms as names, as BEES walks its
  token maps (BEES `development-plan/tempus-design.md` section 4, OQ-7); typed decode stays for the host messages, where an
  unknown tag or key is a build fault (`host-interface/v1.md` 3.4). Open: confirming the behaviour by running it, and
  the cost of the walker.

## 16. Dependencies on other work

- BEES (`/Users/yenrab/project-bees`): the Swift TEMPUS client library, used in place and not copied; the update of
  its `callFrame` (requirement 5.10); fixes to it as bugs are found; the bridge, TRUST and TEMPUS nodes for the test
  network; and any change that OI-5 requires (OI-3 needs none, ruled 2026-12-01); and the Swift library's opt-in `call` hook in `TempusNode` for
  messages, and the test network changes for messages (OI-24, OI-25).
- Silica (https://github.com/Silica-Language-and-Compiler/silica): FFI to a C interface (present in
  `trials/ffi_addition`), actors, supervisors, and the compiler binaries from its releases (requirement 2.9).
- A Swift host with a C interface for the window, the controls, the Keychain, the listener and the messages, linked with
  the Swift client library.
- Network owners who publish names with marks, publish network files outside the network, and issue passes to viewers
  that are to receive messages.

## 17. Out of scope for version 1

Other platforms, audio and video, live subscriptions, stored values, actions on the person's machine, appearance
control, editing in place, bridge discovery, automatic pass renewal, guest access, a naming service, and any link
scheme other than `tempus://`. For messages: NAT traversal, relay or store-and-forward (nothing carries a message for a
sender), receiving while the app is closed, keeping messages after the app quits, system notifications, a per-message
signature, group messages, connection reuse and a persistent channel, commands carried by messages, and carriers other than
TLS 1.3 over TCP.

## 18. Messages (ruled 2026-11-24)

Source: the rulings OM-1 to OM-19 in `proposals/tempus-node-messages.md`, and its section 0 (2026-12-01), which holds the
wire definition: a message is a TRUST `call` to `tempus_message:deliver` with arguments `[Topic, Body]`, answered by a
`result`. Nothing here is built, and the BEES side is not built either (OI-24).

### 18.1 Sending

1. The viewer must be able to send one message to one node: a message names the recipient's key (its peer id, the SHA-512 of its
   public key), carries a topic (opaque bytes, 1 to 32) and a body (0 to 16,384 bytes), and is sent through the Swift library on
   its own TLS 1.3 connection, as a `call` frame built with `callFrame` (section 0 of the proposal). It is one message per
   connection: one request and one reply, then close.
2. After admission the viewer must check that the connected node's id is the recipient's id, and close without sending if it
   is not.
3. The person sends by a compose form: recipient key and address, topic, body. The form shows the reply, or "not delivered".
   "Not delivered" is all the viewer can say, because a refusal, a dead address and a timeout look the same.
4. The recipient is found from the replies to a sample request and from the descriptors of messages received. There is no
   directory and no store reading call. The person may also type a key and address.
5. A message is never sent automatically, on a timer or from a command in a reply. It is sent only when the person acts.
   Nothing is relayed or stored for later delivery.

### 18.2 Receiving and the listener

1. While the app is open and receiving is on for at least one network, the viewer must listen on a fixed port (configurable)
   (OM-17). It must stop listening when the app quits, and it receives nothing then.
2. Receiving is off by default, set per network. With receiving off for a network the viewer refuses every message for it
   by closing without a reply.
3. The accepted sender types are chosen by the person per network, none by default. Any admitted peer may try to send; the
   viewer's accepted set decides (OM-5).
4. A sender may be blocked by key. A message from a blocked key is refused by closing.
5. A per-sender rate (default 10 a minute) applies, and a message over it is refused. These are the viewer's own limits; the
   library's node-wide bounds apply as well (OM-8, OM-12).
6. The viewer must check a received message against the bounds of the proposal's section 0 (a `call`, not a `cast`; `m` is
   `tempus_message` and `f` is `deliver`; exactly two binary arguments, a topic of 1 to 32 bytes and a body of up to 16,384
   bytes) and refuse one that fails, by closing with no reply. There is no `to` field: the connection was admitted by the
   viewer, so the viewer is the recipient.
7. The viewer replies to a message with an empty body as acknowledgement (ruled 2026-11-30). It does
   not deduplicate by library; if it shows the same message twice because of a retry, that is how it behaves (OM-6).
8. No message is delivered while the viewer is closed. NAT and a closed firewall make the viewer unreachable, and v1 does nothing
   about that (OM-15).

### 18.3 Gossip membership and the edge token

1. The viewer joins gossip as an edge (OM-19): it asks a sentinel, is inserted into the edge store, and other nodes learn its
   address by shuffling. It runs the join and the shuffle timers and keeps the three stores through the Swift library's
   `TempusNode` (requirement 2.7).
2. The viewer's pass (requirement 4.4), a `tempus_edge` token, is its edge token for gossip as well; no second token is
   issued or held (2026-12-01).
3. In the test network the pass is signed for the viewer's own key by the test-only tool of requirement 4.9, with the
   test producer seed, and must not appear in a production build.
4. The viewer joins gossip only for a network that has a sentinel in its network file and has receiving on (ruled
   2026-11-30). Turning receiving off for a network leaves that network's gossip.
   Sentinels are listed in the network file as IPv4 literals with ports and pinned certificates (`network-file/v1.md`,
   NF-6, because the library's `Sentinel` takes an IPv4 literal).

### 18.4 Advertised address

1. The viewer advertises one `host:port` that other nodes dial. The person may edit it. Its default is the machine's LAN
   address and the configured fixed port.
2. The advertised address is a claim. The viewer must show it, say that it may be unreachable, and say that the viewer cannot
   tell whether it is reachable (no NAT handling in v1, OM-15).

### 18.5 Messages view

1. A messages view lists received messages newest first: network, sender key fingerprint, topic, time, and a preview. A message
   opens to show the full body as text.
2. A badge and a count in the tab bar or sidebar show unread messages. There are no system notifications.
3. The body is shown as plain text only. It is never interpreted: no link in it is followed or opened for the person, no
   `tempus://` address in it is opened automatically, and no image or markup is drawn.
4. Messages are kept in memory only, while the app is open (OM-18). At most the stored cap (default 1,000) are kept; the oldest
   is dropped. Nothing is written to disk.
5. From a message the person may block its sender's key, or start a reply in the compose form with the sender's descriptor, which
   is usable only if its address works (3.4 of the proposal).

### 18.6 Controls

Per network: receiving on or off (default off), accepted sender types (default none), the blocked keys. For the viewer: the
listening port, the advertised address, the per-sender rate, and the stored cap. All of these are configuration values
(section 11), and the rate and the cap are limits of section 11.

### 18.7 Security posture

1. A message is data to show. No command is executed from a message (OM-16, requirement R3). A message holds no
   command vocabulary, and the viewer must not pass a message body to the command checker or to the address parser.
2. Admission is the only authentication. A message has no signature of its own (OM-10). The sender shown is the key proved by
   admission, and the viewer shows its fingerprint and no name the sender chose.
3. The listener is open only while the app is open, only for networks with receiving on, and refuses by closing with no reason.
4. A flood is limited by the per-sender rate, the stored cap, the library's node-wide bounds and the connection deadline. A
   peer with many valid tokens can still fill the view up to the cap.
5. A message received from one network is shown under that network and never changes state of another (requirement 4.8).

### 18.8 Consequences elsewhere

- Application shell: the messages view and badge, the settings (requirement 13.1, items 5 and 6).
- Keychain: one seed per network serves both roles (requirements 4.3 and 4.7).
- Test passes: the one pass the test tool signs serves gossip too (requirements 4.4 and 4.9).
- Architecture: a listener and a gossip peer in the Swift host (the Swift library's `TempusNode`), with the message store in the host's observable state (2.3,
  2.8). They must not block a window (2.6).

### 18.9 Conformance and verification

1. The vectors of `proposals/tempus-node-messages.md` section 0 (`call` and `result` bytes for fixed inputs, and refused
   cases) are run against the reader the viewer uses, and the viewer's builder produces the same bytes for the same inputs.
2. The accept rules, the block list, the per-sender rate and the stored cap are golden trials of the Silica or Swift part that holds them.
3. The window parts (messages view, compose form, settings) are on the written checklist of 14.3.
4. The test network of 14.6 has a node that sends the viewer a message and the viewer sends to an edge (proposal section 5).
