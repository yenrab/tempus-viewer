// The host's codec for its messages with the core (host-interface/v1.md section 3): one ETF term, {Tag, Map}, with atom
// keys. Bounds are applied while decoding: at most 1 MiB and nesting depth 64 (HI-8). Map keys are written in name
// order, as Silica writes them (10.1). Replies and files never pass through here: the core checks those.
import Foundation

indirect enum V: Equatable {
    case atom(String)
    case int(Int64)
    case bin([UInt8])
    case list([V])
    case tuple([V])
    case map([String: V])

    var atomName: String? { if case .atom(let s) = self { return s }; return nil }
    var intValue: Int64? { if case .int(let n) = self { return n }; return nil }
    var bytes: [UInt8]? { if case .bin(let b) = self { return b }; return nil }
    var text: String? { bytes.map { String(decoding: $0, as: UTF8.self) } }
    var items: [V]? { if case .list(let l) = self { return l }; return nil }
    var elements: [V]? { if case .tuple(let e) = self { return e }; return nil }
    var fields: [String: V]? { if case .map(let m) = self { return m }; return nil }
    var boolValue: Bool? {
        switch atomName { case "true": return true; case "false": return false; default: return nil }
    }

    static func text(_ s: String) -> V { .bin(Array(s.utf8)) }
    static func bool(_ b: Bool) -> V { .atom(b ? "true" : "false") }
}

struct ETFError: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

enum ETF {
    static let sizeMax = 1 << 20
    static let depthMax = 64

    /// One message: 131, then {Tag, Map}.
    static func message(_ tag: String, _ keys: [String: V] = [:]) -> [UInt8] {
        var out: [UInt8] = [131]
        write(.tuple([.atom(tag), .map(keys)]), into: &out)
        return out
    }

    static func encode(_ v: V) -> [UInt8] {
        var out: [UInt8] = [131]
        write(v, into: &out)
        return out
    }

    static func write(_ v: V, into out: inout [UInt8]) {
        switch v {
        case .atom(let s):
            let b = Array(s.utf8)
            if b.count < 256 { out += [119, UInt8(b.count)] + b } else { out += [118] + be16(b.count) + b }
        case .int(let n):
            if n >= 0 && n < 256 { out += [97, UInt8(n)] }
            else if n >= Int64(Int32.min) && n <= Int64(Int32.max) { out += [98] + be32(UInt32(bitPattern: Int32(n))) }
            else {
                var m = n.magnitude
                var digits: [UInt8] = []
                while m > 0 { digits.append(UInt8(m & 0xff)); m >>= 8 }
                out += [110, UInt8(digits.count), n < 0 ? 1 : 0] + digits
            }
        case .bin(let b):
            out += [109] + be32(UInt32(b.count)) + b
        case .list(let l):
            if l.isEmpty { out.append(106); return }
            out += [108] + be32(UInt32(l.count))
            for x in l { write(x, into: &out) }
            out.append(106)
        case .tuple(let e):
            if e.count < 256 { out += [104, UInt8(e.count)] } else { out += [105] + be32(UInt32(e.count)) }
            for x in e { write(x, into: &out) }
        case .map(let m):
            out += [116] + be32(UInt32(m.count))
            for k in m.keys.sorted(by: { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }) {
                write(.atom(k), into: &out)
                write(m[k]!, into: &out)
            }
        }
    }

    static func be16(_ n: Int) -> [UInt8] { [UInt8((n >> 8) & 0xff), UInt8(n & 0xff)] }
    static func be32(_ n: UInt32) -> [UInt8] { [UInt8(n >> 24), UInt8((n >> 16) & 0xff), UInt8((n >> 8) & 0xff), UInt8(n & 0xff)] }

    static func decode(_ b: [UInt8]) throws -> V {
        guard b.count <= sizeMax else { throw ETFError("too_large") }
        guard b.first == 131 else { throw ETFError("bad_version") }
        var r = Reader(b: b, i: 1)
        let v = try r.term(0)
        guard r.i == b.count else { throw ETFError("trailing_bytes") }
        return v
    }

    /// A message {Tag, Map}: its tag and keys.
    static func decodeMessage(_ b: [UInt8]) throws -> (String, [String: V]) {
        guard case .tuple(let e) = try decode(b), e.count == 2, let tag = e[0].atomName, let keys = e[1].fields else {
            throw ETFError("not a message")
        }
        return (tag, keys)
    }

    struct Reader {
        let b: [UInt8]
        var i: Int

        mutating func need(_ n: Int) throws { if n < 0 || i + n > b.count { throw ETFError("truncated") } }
        mutating func u8() throws -> Int { try need(1); defer { i += 1 }; return Int(b[i]) }
        mutating func u16() throws -> Int { try need(2); defer { i += 2 }; return Int(b[i]) << 8 | Int(b[i + 1]) }
        mutating func u32() throws -> Int {
            try need(4); defer { i += 4 }
            return Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3])
        }
        mutating func take(_ n: Int) throws -> [UInt8] { try need(n); defer { i += n }; return Array(b[i..<i + n]) }

        mutating func term(_ depth: Int) throws -> V {
            let tag = try u8()
            switch tag {
            case 97: return .int(Int64(try u8()))
            case 98: return .int(Int64(Int32(bitPattern: UInt32(try u32()))))
            case 110:
                let n = try u8(), sign = try u8()
                guard n <= 8 else { throw ETFError("unsupported") }
                let digits = try take(n)
                var m: UInt64 = 0
                for d in digits.reversed() { m = m << 8 | UInt64(d) }
                if sign == 0 { guard m <= UInt64(Int64.max) else { throw ETFError("out_of_range") }; return .int(Int64(m)) }
                guard m <= UInt64(Int64.max) + 1 else { throw ETFError("out_of_range") }
                return .int(m == UInt64(Int64.max) + 1 ? Int64.min : -Int64(m))
            case 119, 115: return .atom(String(decoding: try take(try u8()), as: UTF8.self))
            case 118, 100: return .atom(String(decoding: try take(try u16()), as: UTF8.self))
            case 109: return .bin(try take(try u32()))
            case 106: return .list([])
            case 107: return .list(try take(try u16()).map { .int(Int64($0)) })
            case 104, 105:
                let n = tag == 104 ? try u8() : try u32()
                guard depth < ETF.depthMax else { throw ETFError("too_deep") }
                try need(n)
                var e: [V] = []
                e.reserveCapacity(n)
                for _ in 0..<n { e.append(try term(depth + 1)) }
                return .tuple(e)
            case 108:
                let n = try u32()
                guard depth < ETF.depthMax else { throw ETFError("too_deep") }
                try need(n)
                var l: [V] = []
                l.reserveCapacity(n)
                for _ in 0..<n { l.append(try term(depth + 1)) }
                guard try u8() == 106 else { throw ETFError("bad_tag") }
                return .list(l)
            case 116:
                let n = try u32()
                guard depth < ETF.depthMax else { throw ETFError("too_deep") }
                try need(n * 2)
                var m: [String: V] = [:]
                for _ in 0..<n {
                    guard case .atom(let k) = try term(depth + 1) else { throw ETFError("bad_tag") }
                    m[k] = try term(depth + 1)
                }
                return .map(m)
            default: throw ETFError("bad_tag \(tag)")
            }
        }
    }
}
