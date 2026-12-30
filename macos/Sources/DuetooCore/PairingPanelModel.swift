import Foundation

public enum PairingPanelTab: Equatable, Sendable {
    case enterCode
    case scanQR
}

public enum PairingPanelOpenReason: Equatable, Sendable {
    case pairNewDevice
    case incomingAccept
}

/// Pure presentation state for the branded pairing panel (FR-074).
public struct PairingPanelModel: Equatable, Sendable {
    public var tab: PairingPanelTab
    public var deviceName: String
    public var address: String
    public var transportLabel: String
    public var countdownText: String
    public var qrCountdownText: String
    public var errorText: String?
    public var permission: DevicePermission
    public var remember: Bool
    public var startStreamingImmediately: Bool
    public var codeDigits: String
    public var qrURI: String?
    public var triesLeft: Int?

    public init(
        tab: PairingPanelTab,
        deviceName: String = "",
        address: String = "",
        transportLabel: String = "",
        countdownText: String = "",
        qrCountdownText: String = "",
        errorText: String? = nil,
        permission: DevicePermission = .viewOnly,
        remember: Bool = true,
        startStreamingImmediately: Bool = true,
        codeDigits: String = "",
        qrURI: String? = nil,
        triesLeft: Int? = nil
    ) {
        self.tab = tab
        self.deviceName = deviceName
        self.address = address
        self.transportLabel = transportLabel
        self.countdownText = countdownText
        self.qrCountdownText = qrCountdownText
        self.errorText = errorText
        self.permission = permission
        self.remember = remember
        self.startStreamingImmediately = startStreamingImmediately
        self.codeDigits = codeDigits
        self.qrURI = qrURI
        self.triesLeft = triesLeft
    }

    public static func initial(reason: PairingPanelOpenReason) -> PairingPanelModel {
        PairingPanelModel(
            tab: reason == .pairNewDevice ? .scanQR : .enterCode,
            permission: .viewOnly,
            remember: true,
            startStreamingImmediately: true
        )
    }

    public mutating func applyWrongCode(remaining: Int) {
        codeDigits = ""
        triesLeft = remaining
        errorText = "Code doesn't match — \(remaining) tries left"
    }

    public mutating func applyInvalidInput() {
        errorText = "Enter 6 digits"
    }

    public mutating func clearError() {
        errorText = nil
        triesLeft = nil
    }

    public mutating func updateCountdown(remainingSeconds: UInt64) {
        countdownText = PairingMenuTitles.panelCountdown(remainingSeconds: remainingSeconds)
    }

    public mutating func updateQrCountdown(remainingSeconds: UInt64) {
        qrCountdownText = String(
            format: "%d:%02d",
            remainingSeconds / 60,
            remainingSeconds % 60
        )
    }
}
