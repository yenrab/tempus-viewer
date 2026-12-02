// TEST ONLY (requirement 4.9): makes a pass file (network-file/v1.md section 7) for the key in a viewer's key file
// (section 5.4), signed with BEES's fixed test producer: seed 00..1f, kid "k1" (tools/bees_tempus_fixtures.py). Anyone can
// make such a pass; it is valid only on a test network that trusts that producer, such as this project's testnet.
//
//   test-pass KEY.tempuskey [OUT.tempuspass] [--nbf SECONDS] [--exp SECONDS]
//
// Default validity: 2026-01-01 to 2047-01-01, the test network's window (testnet/nodes/testnet_time.py).
import Foundation
import TempusClient

func fail(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(2) }

var args = Array(CommandLine.arguments.dropFirst())
var nbf: Int64 = 1767225600
var exp: Int64 = 2429913600
func option(_ name: String) -> Int64? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count, let v = Int64(args[i + 1]) else { return nil }
    args.removeSubrange(i...(i + 1))
    return v
}
if let v = option("--nbf") { nbf = v }
if let v = option("--exp") { exp = v }
guard args.count == 1 || args.count == 2 else { fail("usage: test-pass KEY.tempuskey [OUT.tempuspass] [--nbf SECONDS] [--exp SECONDS]") }

let keyURL = URL(fileURLWithPath: args[0])
guard let data = try? Data(contentsOf: keyURL), data.count <= 65536 else { fail("cannot read \(args[0])") }
guard case .map(let m)? = try? etfDecode(Array(data)), case .atom("tempus_key")? = m["kind"], case .int(1)? = m["format"],
      case .binary(let pub)? = m["key"], pub.count == 32, case .binary(let network)? = m["network"] else {
    fail("\(args[0]) is not a key file (network-file/v1.md 5.4)")
}

let producerSeed: [UInt8] = (0..<32).map { UInt8($0) }          // TEST ONLY: BEES's fixed test producer
do {
    let producer = try SigningKey(seed: producerSeed)
    let payload = try tokenPayload(kid: Array("k1".utf8), sub: pub, typ: "tempus_edge", nbf: nbf, exp: exp)
    let token = try producer.sign(payload) + payload
    let pass = try etfEncode(.map(["format": .int(1), "kind": .atom("tempus_pass"), "token": .binary(token)]))
    let out = args.count == 2 ? URL(fileURLWithPath: args[1])
        : keyURL.deletingPathExtension().appendingPathExtension("tempuspass")
    try Data(pass).write(to: out)
    print("wrote \(out.path): a TEST pass for network \(String(decoding: network, as: UTF8.self)), valid \(nbf) to \(exp)")
} catch {
    fail("could not make the pass: \(error)")
}
