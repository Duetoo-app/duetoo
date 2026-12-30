import Foundation

/// Routing decision for Spec 025 Phase 2 (Standard Accessibility vs optional Enhanced Developer Mode).
public enum EnhancedInputRoute: Equatable, Sendable {
    case none
    case standardWire
    case enhancedAdb(serial: String)
}

public struct EnhancedInputDecision: Equatable, Sendable {
    public let effectiveMode: ReverseCastInputMode
    public let route: EnhancedInputRoute
    public let showOfferBanner: Bool

    public init(
        effectiveMode: ReverseCastInputMode,
        route: EnhancedInputRoute,
        showOfferBanner: Bool
    ) {
        self.effectiveMode = effectiveMode
        self.route = route
        self.showOfferBanner = showOfferBanner
    }
}

/// Pure policy deciding active input backend & optional Developer Mode offer banner (Spec 025 D4=A).
public enum EnhancedInputModePolicy {
    public static func evaluate(
        standardState: CastControlState,
        adbSerial: String?,
        enhancedOptIn: Bool,
        bannerDismissed: Bool
    ) -> EnhancedInputDecision {
        // Hard safety gate: never inject input when Reverse Cast is inactive/off.
        if standardState.mode == .off {
            return EnhancedInputDecision(
                effectiveMode: .off,
                route: .none,
                showOfferBanner: false
            )
        }
        if enhancedOptIn, let serial = adbSerial, !serial.isEmpty {
            return EnhancedInputDecision(
                effectiveMode: .enhanced,
                route: .enhancedAdb(serial: serial),
                showOfferBanner: false
            )
        }
        let showOffer = (adbSerial?.isEmpty == false) && !enhancedOptIn && !bannerDismissed
        if standardState.mode == .standard || standardState.mode == .enhanced {
            return EnhancedInputDecision(
                effectiveMode: .standard,
                route: .standardWire,
                showOfferBanner: showOffer
            )
        }
        return EnhancedInputDecision(
            effectiveMode: .needsPermission,
            route: .none,
            showOfferBanner: showOffer
        )
    }
}

/// Attached ADB device identity used to match a Reverse Cast session to its exact USB serial.
public struct AdbDeviceDescriptor: Equatable, Sendable {
    public let serial: String
    public let model: String

    public init(serial: String, model: String) {
        self.serial = serial
        self.model = model
    }
}

/// Pure matcher that binds a Reverse Cast session's `deviceName` to a unique attached ADB serial.
/// Never guesses `serials.first` when multiple or unrelated devices are attached (Spec 025 §3.5).
public enum AdbSerialMatcher {
    public static func match(
        deviceName: String,
        attached: [AdbDeviceDescriptor]
    ) -> String? {
        let target = normalize(deviceName)
        guard !target.isEmpty, !attached.isEmpty else { return nil }
        let matches = attached.filter { descriptor in
            let model = normalize(descriptor.model)
            guard !model.isEmpty else { return false }
            return target == model || target.contains(model) || model.contains(target)
        }
        return matches.count == 1 ? matches[0].serial : nil
    }

    private static func normalize(_ raw: String) -> String {
        raw.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

/// Pure `adb shell input` argument builder for Enhanced Developer Mode (Spec 025 Phase 2).
public enum AdbInputCommandBuilder {
    public static func tap(
        serial: String,
        normX: UInt16,
        normY: UInt16,
        screenWidth: Int,
        screenHeight: Int
    ) -> [String] {
        let px = pixelCoord(norm: normX, size: screenWidth)
        let py = pixelCoord(norm: normY, size: screenHeight)
        return ["-s", serial, "shell", "input", "tap", "\(px)", "\(py)"]
    }

    // swiftlint:disable:next function_parameter_count
    public static func swipe(
        serial: String,
        fromNormX: UInt16,
        fromNormY: UInt16,
        toNormX: UInt16,
        toNormY: UInt16,
        durationMs: Int,
        screenWidth: Int,
        screenHeight: Int
    ) -> [String] {
        let x1 = pixelCoord(norm: fromNormX, size: screenWidth)
        let y1 = pixelCoord(norm: fromNormY, size: screenHeight)
        let x2 = pixelCoord(norm: toNormX, size: screenWidth)
        let y2 = pixelCoord(norm: toNormY, size: screenHeight)
        let clampedMs = max(30, min(2000, durationMs))
        return ["-s", serial, "shell", "input", "swipe", "\(x1)", "\(y1)", "\(x2)", "\(y2)", "\(clampedMs)"]
    }

    public static func nav(
        serial: String,
        action: ReverseCastNavActionType
    ) -> [String] {
        switch action {
        case .back:
            return ["-s", serial, "shell", "input", "keyevent", "4"]
        case .home:
            return ["-s", serial, "shell", "input", "keyevent", "3"]
        case .recents:
            return ["-s", serial, "shell", "input", "keyevent", "187"]
        case .notifications:
            return ["-s", serial, "shell", "cmd", "statusbar", "expand-notifications"]
        }
    }

    public static func key(
        serial: String,
        event: CastKeyEvent
    ) -> [String]? {
        if event.action == .up { return nil }
        if event.action == .text {
            return asciiInputText(serial: serial, text: event.text)
        }
        guard let code = androidKeyCode(for: event.logicalKey) else { return nil }
        return ["-s", serial, "shell", "input", "keyevent", "\(code)"]
    }

    private static let logicalKeyCodes: [ReverseCastLogicalKey: Int] = [
        .enter: 66,
        .backspace: 67,
        .tab: 61,
        .escape: 111,
        .arrowUp: 19,
        .arrowDown: 20,
        .arrowLeft: 21,
        .arrowRight: 22,
        .deleteForward: 112,
        .space: 62
    ]

    private static func androidKeyCode(for key: ReverseCastLogicalKey) -> Int? {
        logicalKeyCodes[key]
    }

    private static func asciiInputText(serial: String, text: String) -> [String]? {
        guard !text.isEmpty else { return nil }
        var escaped = ""
        for scalar in text.unicodeScalars {
            if scalar.value < 0x20 || scalar.value > 0x7E {
                // Non-ASCII (e.g. Arabic) falls back to Standard UTF-8 wire.
                return nil
            }
            if scalar == " " {
                escaped.append("%s")
            } else if isShellUnsafe(scalar) {
                escaped.append("\\")
                escaped.unicodeScalars.append(scalar)
            } else {
                escaped.unicodeScalars.append(scalar)
            }
        }
        return ["-s", serial, "shell", "input", "text", escaped]
    }

    private static func isShellUnsafe(_ scalar: UnicodeScalar) -> Bool {
        let unsafe = "\"'\\$`!&|;<>()*?[]{}~"
        return unsafe.unicodeScalars.contains(scalar)
    }

    private static func pixelCoord(norm: UInt16, size: Int) -> Int {
        let maxPx = max(1, size - 1)
        let ratio = Double(norm) / 65535.0
        return Int((ratio * Double(maxPx)).rounded())
    }
}
