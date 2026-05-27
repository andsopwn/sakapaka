import Foundation
import Darwin

struct NetworkByteSnapshot: Equatable, Sendable {
    let received: UInt64
    let sent: UInt64
    let sampledAt: Date
}

struct NetworkRate: Equatable, Sendable {
    let receivedPerSecond: Double
    let sentPerSecond: Double
}

enum NetworkRateCalculator {
    static func rate(previous: NetworkByteSnapshot, current: NetworkByteSnapshot) -> NetworkRate? {
        guard current.received >= previous.received, current.sent >= previous.sent else {
            return nil
        }

        let elapsed = current.sampledAt.timeIntervalSince(previous.sampledAt)
        guard elapsed > 0 else {
            return NetworkRate(receivedPerSecond: 0, sentPerSecond: 0)
        }

        return NetworkRate(
            receivedPerSecond: Double(current.received - previous.received) / elapsed,
            sentPerSecond: Double(current.sent - previous.sent) / elapsed
        )
    }
}

struct NetworkProvider: MetricProvider {
    var providedKinds: [MetricKind] { [.network] }

    private var previousSnapshot: NetworkByteSnapshot?

    mutating func sample() -> [MetricValue] {
        guard let current = Self.readBytes() else {
            return [.unavailable(.network)]
        }

        let rate: NetworkRate
        if let previousSnapshot {
            guard let availableRate = NetworkRateCalculator.rate(previous: previousSnapshot, current: current) else {
                self.previousSnapshot = current
                return [.unavailable(.network)]
            }
            rate = availableRate
        } else {
            rate = NetworkRate(receivedPerSecond: 0, sentPerSecond: 0)
        }
        previousSnapshot = current

        return [Self.metricValue(from: rate, updatedAt: current.sampledAt)]
    }

    static func metricValue(from rate: NetworkRate, updatedAt: Date) -> MetricValue {
        MetricValue(
            kind: .network,
            value: rate.receivedPerSecond + rate.sentPerSecond,
            unit: "B/s",
            state: .available,
            updatedAt: updatedAt,
            components: [
                "download": rate.receivedPerSecond,
                "upload": rate.sentPerSecond
            ]
        )
    }

    private static func readBytes() -> NetworkByteSnapshot? {
        readBytesFromRoutingTable()
    }

    private static func readBytesFromRoutingTable() -> NetworkByteSnapshot? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0

        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else {
            return nil
        }

        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0 else {
            return nil
        }

        return parseRoutingTableBytes(Array(buffer.prefix(min(length, buffer.count))), sampledAt: Date())
    }

    static func parseRoutingTableBytes(_ bytes: [UInt8], sampledAt: Date) -> NetworkByteSnapshot? {
        var received: UInt64 = 0
        var sent: UInt64 = 0
        var foundUsableInterfaceMessage = false
        var offset = 0

        while offset < bytes.count {
            let commonHeaderSize = MemoryLayout<UInt16>.size + MemoryLayout<UInt8>.size + MemoryLayout<UInt8>.size
            guard offset + commonHeaderSize <= bytes.count else {
                return nil
            }

            let messageLength = bytes.withUnsafeBytes { rawBuffer in
                Int(rawBuffer.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            }
            guard messageLength > 0, offset + messageLength <= bytes.count else {
                return nil
            }

            let messageTypeOffset = offset + MemoryLayout<UInt16>.size + MemoryLayout<UInt8>.size
            let messageType = bytes.withUnsafeBytes { rawBuffer in
                rawBuffer.loadUnaligned(fromByteOffset: messageTypeOffset, as: UInt8.self)
            }

            if messageType == UInt8(RTM_IFINFO2), messageLength >= MemoryLayout<if_msghdr2>.size {
                let message = bytes.withUnsafeBytes { rawBuffer in
                    rawBuffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                }

                if (message.ifm_flags & Int32(IFF_LOOPBACK)) == 0,
                   (message.ifm_flags & Int32(IFF_UP)) != 0 {
                    foundUsableInterfaceMessage = true
                    received += UInt64(message.ifm_data.ifi_ibytes)
                    sent += UInt64(message.ifm_data.ifi_obytes)
                }
            }

            offset += messageLength
        }

        guard foundUsableInterfaceMessage else {
            return nil
        }

        return NetworkByteSnapshot(received: received, sent: sent, sampledAt: sampledAt)
    }
}
