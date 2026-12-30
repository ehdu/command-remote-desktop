// What the two sides agree on: port, messages and version. And this Mac's addresses.
// Messages: [type: 1 byte][size: 4 bytes, big-endian][content]
import Foundation
import Network

#if TESTING // only for the automated test
let PORT: UInt16 = 25251
#else
let PORT: UInt16 = 25250
#endif
let BITRATE_MAX = 80_000_000
let BITRATE_MIN = 1_500_000
let REMOTE_RTT = 0.012 // seconds of round trip: above this, the network is not the home one
#if TESTING
let DROP_GRACE = 3.0
let RETRY_DELAY = 0.5
#else
let DROP_GRACE = 60.0 // time to reconnect after a drop, before locking and giving the screen back
let RETRY_DELAY = 5.0 // between a failed attempt to lock and the next one
#endif

enum Msg {
    // client -> Mac
    static let signIn: UInt8 = 1, moveTo: UInt8 = 2, button: UInt8 = 3, wheel: UInt8 = 4, keyCode: UInt8 = 5
    static let text: UInt8 = 6, requestKeyframe: UInt8 = 7, ping: UInt8 = 8, received: UInt8 = 9
    static let fileStart: UInt8 = 10, fileData: UInt8 = 11, fileEnd: UInt8 = 12, fileAck: UInt8 = 13, fileRequest: UInt8 = 14, fileCancel: UInt8 = 15
    static let quality: UInt8 = 16, letter: UInt8 = 17, quit: UInt8 = 18, pause: UInt8 = 19, copyPending: UInt8 = 20
    // Mac -> client
    static let reply: UInt8 = 129, screen: UInt8 = 130, frame: UInt8 = 131, macText: UInt8 = 132, pong: UInt8 = 133, cursor: UInt8 = 134, sound: UInt8 = 135, backdrop: UInt8 = 146, pasteMenu: UInt8 = 147, version: UInt8 = 148
    static let fileOffer: UInt8 = 140, fileDataMac: UInt8 = 141, fileEndMac: UInt8 = 142, fileAckMac: UInt8 = 143, fileReady: UInt8 = 144, fileError: UInt8 = 145
}

/// Version of the conversation between the two sides. Whoever does not send one predates it: counts as 1.
/// A new message the other side can ignore changes nothing here; a format change raises `current`; `minimum` only goes up when the old version can no longer be served.
enum ProtocolVersion {
    static let current = 2, minimum = 1
    static func of(_ login: [String: String]) -> Int { Int(login["protocolo"] ?? "") ?? 1 }
}

/// One line per entry: part of the text may come from the other side, and a line break there would create a false line.
func log(_ t: String) { FileHandle.standardError.write(Data("\(Date()) \(singleLine(t))\n".utf8)) }
func singleLine(_ t: String) -> String { String(String.UnicodeScalarView(t.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : $0 })) }

/// The account name, as the person typed it on Windows: upper and lower case do not matter.
func sameAccount(_ typed: String, _ account: String = NSUserName()) -> Bool { typed.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(account) == .orderedSame }

/// This machine's IPv4 addresses, with the interface name.
private func addresses() -> [(network: String, ip: UInt32)] {
    var list: UnsafeMutablePointer<ifaddrs>?, foundItems: [(String, UInt32)] = []
    guard getifaddrs(&list) == 0 else { return [] }
    defer { freeifaddrs(list) }
    var p = list
    while let i = p {
        defer { p = i.pointee.ifa_next }
        guard let a = i.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), i.pointee.ifa_flags & UInt32(IFF_RUNNING) != 0 else { continue }
        foundItems.append((String(cString: i.pointee.ifa_name), a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }))
    }
    return foundItems
}
private func dotted(_ ip: UInt32) -> String { "\(ip >> 24).\((ip >> 16) & 255).\((ip >> 8) & 255).\(ip & 255)" }

/// This machine's IP on Tailscale (range 100.64.0.0/10), or nil if it is off.
func ipTailscale() -> String? { addresses().first { $0.network.hasPrefix("utun") && $0.ip >> 22 == 0x64400000 >> 22 }.map { dotted($0.ip) } }
/// IP on the home network (Wi-Fi or cable).
func ipLocal() -> String? { addresses().filter { $0.network.hasPrefix("en") && isPrivateNetwork($0.ip) && $0.ip >> 16 != 0xA9FE }.min { $0.network < $1.network }.map { dotted($0.ip) } }

/// Home networks, VPNs (the Tailscale range included) and the Mac itself. Whoever comes straight from the internet is not served, even with the port open on the router.
func isPrivateNetwork(_ ip: UInt32) -> Bool {
    ip >> 24 == 10 || ip >> 20 == 0xAC1 || ip >> 16 == 0xC0A8 || ip >> 22 == 0x64400000 >> 22 || ip >> 16 == 0xA9FE || ip >> 24 == 127
}
func isPrivateNetwork(_ e: NWEndpoint) -> Bool {
    guard case .hostPort(let h, _) = e else { return false }
    func v4(_ a: IPv4Address) -> Bool { isPrivateNetwork(a.rawValue.reduce(0) { $0 << 8 | UInt32($1) }) }
    switch h {
    case .ipv4(let a): return v4(a)
    case .ipv6(let a): return a.asIPv4.map(v4) ?? (a.isLinkLocal || a.isLoopback || a.rawValue[a.rawValue.startIndex] & 0xFE == 0xFC)
    default: return false
    }
}

extension Data {
    func u16(_ i: Int) -> UInt16 { UInt16(self[startIndex + i]) << 8 | UInt16(self[startIndex + i + 1]) }
    func i16(_ i: Int) -> Int16 { Int16(bitPattern: u16(i)) }
    func u32(_ i: Int) -> UInt32 { UInt32(u16(i)) << 16 | UInt32(u16(i + 2)) }
    mutating func appendBE(_ v: UInt32) { Swift.withUnsafeBytes(of: v.bigEndian) { append(contentsOf: $0) } }
}
