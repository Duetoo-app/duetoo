import Foundation

/// One delivered Mac notification for dedupe / SYNC_END.
public struct DeliveredLedgerEntry: Equatable, Sendable {
    public var identifier: String
    public var contentHash: Data
    public var time: Int

    public init(identifier: String, contentHash: Data, time: Int) {
        self.identifier = identifier
        self.contentHash = contentHash
        self.time = time
    }
}

/// Per-device `notifId → entry` map, capped at 200 (Spec 023 §4.3).
public final class DeliveredLedger {
    public static let maxEntriesPerDevice = 200

    private var devices: [Data: [UInt64: DeliveredLedgerEntry]] = [:]
    private var order: [Data: [UInt64]] = [:]

    public init() {}

    public func entry(
        deviceId: Data,
        notifId: UInt64
    ) -> DeliveredLedgerEntry? {
        devices[deviceId]?[notifId]
    }

    public func record(
        deviceId: Data,
        notifId: UInt64,
        identifier: String,
        contentHash: Data,
        time: Int
    ) {
        var map = devices[deviceId] ?? [:]
        var ids = order[deviceId] ?? []
        if map[notifId] == nil {
            ids.append(notifId)
        }
        map[notifId] = DeliveredLedgerEntry(
            identifier: identifier,
            contentHash: contentHash,
            time: time
        )
        while map.count > Self.maxEntriesPerDevice, let oldest = ids.first {
            ids.removeFirst()
            map.removeValue(forKey: oldest)
        }
        devices[deviceId] = map
        order[deviceId] = ids
    }

    public func remove(deviceId: Data, notifId: UInt64) -> String? {
        let identifier = devices[deviceId]?[notifId]?.identifier
        devices[deviceId]?.removeValue(forKey: notifId)
        order[deviceId]?.removeAll { $0 == notifId }
        return identifier
    }

    /// Identifiers for delivered notifications not in `keep`.
    public func removeMissing(
        deviceId: Data,
        keep: Set<UInt64>
    ) -> [String] {
        guard let map = devices[deviceId] else { return [] }
        var removed: [String] = []
        for (id, entry) in map where !keep.contains(id) {
            removed.append(entry.identifier)
            devices[deviceId]?.removeValue(forKey: id)
            order[deviceId]?.removeAll { $0 == id }
        }
        return removed
    }

    public func clear(deviceId: Data) -> [String] {
        let ids = (devices[deviceId] ?? [:]).values.map(\.identifier)
        devices.removeValue(forKey: deviceId)
        order.removeValue(forKey: deviceId)
        return ids
    }

    public func count(deviceId: Data) -> Int {
        devices[deviceId]?.count ?? 0
    }
}
