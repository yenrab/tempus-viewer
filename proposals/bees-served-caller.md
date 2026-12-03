# BEES change requests: who called, and who was called

Status: 2026-12-03, written for the owner to take to BEES (this project does not change `project-bees`). Found while
starting the viewer's phase 2 (messages). BEES checked at `main` b9b2369.

## What is missing

A serving `TempusNode` (BEES T9, `example_tempus_clients/swift/lib/TempusNode/Serve.swift`) hands the application each
admitted call as a `ServedRequest`: its arguments, the function's text, its place in the table, and whether it is a
call. It does not say **who called**. An exported function's `run` gets the arguments only. The node knows the caller:
it admitted the connection and holds the peer's descriptor and type. At `Node.swift:702` it builds the request with
`peer` and `typ` in hand and passes neither.

A TEMPUS message (`proposals/tempus-node-messages.md` section 0) is a `call` to `tempus_message:deliver` with the
arguments `[Topic, Body]` and nothing else, because admission is the authentication (OM-10). So the caller is known only
from admission, and without it the viewer cannot meet these requirements of `TEMPUS-viewer-requirements.md`:

| Requirement | Needs |
| --- | --- |
| 18.2.4: a message from a blocked key is refused | the caller's peer id |
| 18.2.5: a per-sender rate (10 a minute) | the caller's peer id |
| 18.2.3: the accepted sender types (always edge today: NQ-26) | the caller's type |
| 18.5.1, 18.7.2: show the sender's key fingerprint | the caller's public key or id |
| 18.5.5: reply from a message, with the sender's descriptor | the caller's advertised address |

## The change asked for

Add the admitted caller to `ServedRequest`, read-only:

```swift
public final class ServedRequest: @unchecked Sendable {
    public let args: [Term]
    public let mfa: String
    public let slot: Int
    public let isCall: Bool
    /// The admitted caller: its descriptor (id = SHA-512 of the key proved by TLS, the key, the address it advertised,
    /// its token) and its type as its token states it ("tempus_edge", ...). Never what a frame claims.
    public let peer: Descriptor
    public let peerType: String
    ...
}
```

and pass them where it is built (`Node.swift:702`):

```swift
serving.requests(ServedRequest(args: args, mfa: r.mfa, slot: slot, isCall: r.isCall, peer: peer, peerType: typ,
                               number: n, node: self))
```

The Silica node part (`bees_tempus_serve.part`) should give its application the same, so the two libraries stay alike.
A trial leaf can check that the id handed over is the TLS key's SHA-512 and not an advert's claim.

## Second change: check the callee before sending

Requirement 18.1.2: after admission the viewer must check that the connected node's id is the recipient's, and close
without sending if it is not. Neither way the Swift library offers to call does this:

- `dial(...)` (`TempusClient/Connection.swift`) sends the request as soon as admission ends; the peer's descriptor is
  reported only afterwards (`Outcome.advert`). `Verifier` cannot be told which peer to expect.
- `TempusNode.call(store:callee:request:)` checks the callee's descriptor before dialing, but after admission
  (`NodeConnection.swift`, `dialed`) sends the request without comparing the admitted peer's id with `callee.id`.

Asked for: an optional expected peer id on `dial` (for example `expect: Bytes? = nil`), and the same check in
`TempusNode.call` against `callee.id`. When the admitted peer's id (the SHA-512 of the key proved by TLS) differs, close
before sending, with an outcome that says so (`refused at=advert`, "not the expected peer"). Without it, a message to a
key at an address now held by another admitted node would be delivered to that other node.

## Why this is safe

The values are the ones the node already admitted against the producer's signature and the proof of possession, so the
application learns nothing a frame could forge. `ServedRequest` only gains two read-only properties, so existing
applications are unaffected.

## Until then (owner, 2026-12-03, for the first change)

The viewer builds the rest of phase 2: the `TempusNode` spike (listener, gossip, firewall), sending messages, the
messages view and the settings. Receiving stays off until BEES has this change, because a message whose sender is
unknown cannot be checked against the block list or the per-sender rate.
