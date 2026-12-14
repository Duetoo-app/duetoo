import Foundation

/// Which sessions receive a display source's VIDF bitstream.
public enum VideoRoutePlan {
    public static func sessionDeviceIds(
        for sourceId: DisplaySourceID,
        bindings: [SessionDisplayBinding]
    ) -> [Data] {
        bindings
            .filter { $0.sourceId == sourceId && $0.canReceiveVideo }
            .map(\.deviceId)
    }
}
