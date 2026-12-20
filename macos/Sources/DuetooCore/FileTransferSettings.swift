import Foundation

/// Per-device Files On/Off store (own consent store; no TrustRecord change).
///
/// Default is On (= ask each batch). Entries are stamped with the trust epoch
/// so a re-pair after Forget never inherits old consent (decision sheet S3).
public final class FileTransferSettings {
    private let store: FileTransferSettingsStore
    private var trustLookup: (Data) -> TrustRecord?

    public init(
        store: FileTransferSettingsStore,
        trustLookup: @escaping (Data) -> TrustRecord? = { _ in nil }
    ) {
        self.store = store
        self.trustLookup = trustLookup
    }

    public func setTrustLookup(_ lookup: @escaping (Data) -> TrustRecord?) {
        trustLookup = lookup
    }

    /// Effective Files setting; missing or stale epoch ⇒ On.
    public func isEnabled(deviceId: Data) -> Bool {
        guard let stamped = store.load(deviceId: deviceId) else { return true }
        return stamped.value(for: trustLookup(deviceId)) ?? true
    }

    public func setEnabled(_ enabled: Bool, deviceId: Data, epoch: TrustEpoch) {
        store.save(deviceId: deviceId, enabled: enabled, epoch: epoch)
    }

    public func forget(deviceId: Data) {
        store.remove(deviceId: deviceId)
    }
}

/// In-memory settings store for tests.
public final class InMemoryFileTransferSettingsStore: FileTransferSettingsStore {
    private var values: [Data: TrustEpochStamped<Bool>] = [:]

    public init() {}

    public func load(deviceId: Data) -> TrustEpochStamped<Bool>? {
        values[deviceId]
    }

    public func save(deviceId: Data, enabled: Bool, epoch: TrustEpoch) {
        values[deviceId] = TrustEpochStamped(value: enabled, epoch: epoch)
    }

    public func remove(deviceId: Data) {
        values[deviceId] = nil
    }
}
