import Foundation

/// Which sessions receive a display source's VIDF bitstream.
public enum VideoRoutePlan {
    public static func sessionDeviceIds(
        for sourceId: DisplaySourceID,
        bindings: [SessionDisplayBinding],
        suspendedDeviceIds: Set<Data> = []
    ) -> [Data] {
        bindings
            .filter {
                $0.sourceId == sourceId
                    && $0.canReceiveVideo
                    && !suspendedDeviceIds.contains($0.deviceId)
            }
            .map(\.deviceId)
    }

    /// LOCAL_VIDEO_SUSPEND: exclude a session without touching bindings.
    public static func withSuspend(
        deviceId: Data,
        suspended: Bool,
        into set: inout Set<Data>
    ) -> Bool {
        if suspended {
            return set.insert(deviceId).inserted
        }
        return set.remove(deviceId) != nil
    }
}
