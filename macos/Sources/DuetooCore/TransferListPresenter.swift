import Foundation

public struct TransferListRow: Equatable, Sendable {
    public var title: String
    public var subtitle: String
    public var progress: Double
    public var canCancel: Bool
    public var canReveal: Bool

    public init(
        title: String,
        subtitle: String,
        progress: Double,
        canCancel: Bool,
        canReveal: Bool
    ) {
        self.title = title
        self.subtitle = subtitle
        self.progress = progress
        self.canCancel = canCancel
        self.canReveal = canReveal
    }
}

/// Formats transfer snapshots for UI lists (pure).
public enum TransferListPresenter {
    // swiftlint:disable:next cyclomatic_complexity
    public static func rows(
        from snapshots: [TransferSnapshot],
        speedBytesPerSec: Double = 0
    ) -> [TransferListRow] {
        snapshots.map { snap in
            let subtitle: String
            switch snap.state {
            case .awaitingConsent:
                subtitle = "Waiting…"
            case .transferring, .accepted:
                subtitle = speedBytesPerSec > 0
                    ? formatSpeed(speedBytesPerSec)
                    : "Transferring…"
            case .verifying:
                subtitle = "Verifying…"
            case .completed:
                subtitle = "Done"
            case .declined:
                subtitle = "Declined"
            case .cancelled:
                subtitle = "Cancelled"
            case .interrupted:
                subtitle = "Interrupted"
            case .failed(let code):
                subtitle = failureLabel(code)
            case .offered:
                subtitle = "Offered"
            }
            let canCancel: Bool
            switch snap.state {
            case .awaitingConsent, .accepted, .transferring, .verifying, .offered:
                canCancel = true
            default:
                canCancel = false
            }
            return TransferListRow(
                title: snap.sanitizedName,
                subtitle: subtitle,
                progress: snap.progress,
                canCancel: canCancel,
                canReveal: snap.state == .completed && snap.direction == .inbound
            )
        }
    }

    private static func formatSpeed(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_000_000 {
            return String(format: "%.1f MB/s", bytesPerSec / 1_000_000)
        }
        if bytesPerSec >= 1_000 {
            return String(format: "%.0f KB/s", bytesPerSec / 1_000)
        }
        return String(format: "%.0f B/s", bytesPerSec)
    }

    private static func failureLabel(_ code: UInt16) -> String {
        switch code {
        case FileTransferErrorCode.noSpace: return "Out of space"
        case FileTransferErrorCode.fileTooLarge: return "File too large"
        case FileTransferErrorCode.hashMismatch,
             FileTransferErrorCode.sizeMismatch:
            return "Failed — send again"
        case FileTransferErrorCode.sourceUnavailable:
            return "File changed while sending"
        default: return "Failed"
        }
    }
}

public struct FileDropTargetRow: Equatable, Sendable {
    public var deviceId: Data
    public var title: String
    public var enabled: Bool
    public var detail: String

    public init(deviceId: Data, title: String, enabled: Bool, detail: String) {
        self.deviceId = deviceId
        self.title = title
        self.enabled = enabled
        self.detail = detail
    }
}

public struct FileDropDeviceInput: Equatable, Sendable {
    public var id: Data
    public var name: String
    public var hasCapability: Bool
    public var filesEnabled: Bool

    public init(id: Data, name: String, hasCapability: Bool, filesEnabled: Bool) {
        self.id = id
        self.name = name
        self.hasCapability = hasCapability
        self.filesEnabled = filesEnabled
    }
}

/// Mac drop-panel targets (pure).
public enum FileDropTargetsPresenter {
    public static func rows(
        devices: [FileDropDeviceInput]
    ) -> [FileDropTargetRow] {
        var rows: [FileDropTargetRow] = []
        for device in devices {
            if !device.hasCapability {
                rows.append(
                    FileDropTargetRow(
                        deviceId: device.id,
                        title: device.name,
                        enabled: false,
                        detail: "Update Duetoo on \(device.name) to send files"
                    )
                )
            } else if !device.filesEnabled {
                rows.append(
                    FileDropTargetRow(
                        deviceId: device.id,
                        title: device.name,
                        enabled: false,
                        detail: "Files Off"
                    )
                )
            } else {
                rows.append(
                    FileDropTargetRow(
                        deviceId: device.id,
                        title: device.name,
                        enabled: true,
                        detail: "Drop files here"
                    )
                )
            }
        }
        let capable = rows.filter(\.enabled)
        if capable.count >= 2 {
            rows.insert(
                FileDropTargetRow(
                    deviceId: Data(),
                    title: "All devices",
                    enabled: true,
                    detail: "Drop to send to every device"
                ),
                at: 0
            )
        }
        return rows
    }
}
