import Foundation

/// Telefonun Wi-Fi ve hücresel ağdan indirdiği toplam bayt. Hangi oynatıcı açık olursa olsun aynı yoldan okunur.
enum NetworkCounter {
    static var received: UInt32 {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return 0 }
        defer { freeifaddrs(first) }
        var sum: UInt32 = 0
        var next = first
        while let entry = next {
            next = entry.pointee.ifa_next
            guard let address = entry.pointee.ifa_addr, Int32(address.pointee.sa_family) == AF_LINK,
                let data = entry.pointee.ifa_data
            else { continue }
            let name = String(cString: entry.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            sum = sum &+ data.assumingMemoryBound(to: if_data.self).pointee.ifi_ibytes
        }
        return sum
    }
}
