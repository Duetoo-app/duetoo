import Foundation

/// 029 policy seam for `FILE_TRANSFER` (Spec 021 section 7.4).
public final class FileTransferPolicy: ControlFeaturePolicy {
    private let settings: FileTransferSettings

    public init(settings: FileTransferSettings) {
        self.settings = settings
    }

    public func allows(
        direction: ControlPolicyDirection,
        deviceId: Data,
        permission: DevicePermission
    ) -> Bool {
        _ = direction
        _ = permission
        return settings.isEnabled(deviceId: deviceId)
    }

    public static func register(
        in registry: ControlPolicyRegistry,
        settings: FileTransferSettings
    ) {
        registry.register(
            capabilityId: ControlCapabilityId.fileTransfer,
            policy: FileTransferPolicy(settings: settings)
        )
    }
}
