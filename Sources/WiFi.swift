import Foundation
import CoreWLAN
import Darwin

struct WiFiSnapshot {
    var ssid: String?
    var rssi: Int?
    var poweredOn: Bool
    var interfaceName: String?

    static let empty = WiFiSnapshot(ssid: nil, rssi: nil, poweredOn: false, interfaceName: nil)
}

enum WiFi {
    static func snapshot() -> WiFiSnapshot {
        guard let client = CWWiFiClient.shared() as CWWiFiClient?,
              let interface = client.interface() else {
            return .empty
        }
        let poweredOn = interface.powerOn()
        guard poweredOn else { return .empty }
        return WiFiSnapshot(
            ssid: interface.ssid(),
            rssi: interface.rssiValue(),
            poweredOn: true,
            interfaceName: interface.interfaceName
        )
    }

    /// 当前 Wi-Fi 接口的 IPv4 地址。只用于判断“同一 SSID 下 IP 是否变化”，
    /// 不把 VPN/虚拟网卡地址算进来，避免 IPv6 隐私地址或隧道地址频繁变化导致误重试。
    static func ipv4Address(interfaceName: String?) -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        let preferred = interfaceName ?? "en0"
        var fallback: String?

        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let address = interface.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }

            let name = String(cString: interface.ifa_name)
            guard name != "lo0" else { continue }
            if let interfaceName, name != interfaceName { continue }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(
                address,
                socklen_t(address.pointee.sa_len),
                &host,
                socklen_t(host.count),
                nil,
                0,
                NI_NUMERICHOST
            ) == 0 else { continue }

            let ip = String(cString: host)
            if name == preferred { return ip }
            if interfaceName == nil, fallback == nil, name.hasPrefix("en") {
                fallback = ip
            }
        }
        return fallback
    }

    /// 支持通配符（例如 "Office*"），大小写不敏感。
    static func matches(_ ssid: String?, names: [String]) -> Bool {
        guard let ssid = ssid, !ssid.isEmpty else { return false }
        let lower = ssid.lowercased()
        return names.contains { pattern in
            let p = pattern.lowercased()
            if p.contains("*") || p.contains("?") {
                return fnmatch(p, lower, 0) == 0
            }
            return p == lower
        }
    }
}
