import Foundation

/// Spec 047 — Ordered steps in the macOS first-launch Onboarding Wizard.
public enum OnboardingStep: Int, CaseIterable, Equatable, Sendable {
    case welcome = 0
    case trial = 1
    case permissions = 2
    case pairing = 3
    case superpowers = 4
    case ready = 5

    public var title: String {
        switch self {
        case .welcome: return "Welcome"
        case .trial: return "Trial"
        case .permissions: return "Permissions"
        case .pairing: return "Connect"
        case .superpowers: return "Features"
        case .ready: return "Ready"
        }
    }

    public var next: OnboardingStep? {
        OnboardingStep(rawValue: rawValue + 1)
    }

    public var previous: OnboardingStep? {
        OnboardingStep(rawValue: rawValue - 1)
    }
}

/// Spec 047 — The two macOS permissions required for full Duetoo functionality.
public enum OnboardingPermissionKind: String, CaseIterable, Equatable, Sendable {
    case screenRecording
    case accessibility

    public var title: String {
        switch self {
        case .screenRecording: return "Screen Recording"
        case .accessibility: return "Accessibility"
        }
    }

    public var explanation: String {
        switch self {
        case .screenRecording:
            return "To extend your Mac display to your Android tablet or phone."
        case .accessibility:
            return "To let touch, stylus, and shared mouse control your Mac."
        }
    }

    public var settingsBreadcrumb: String {
        switch self {
        case .screenRecording:
            return "Privacy & Security › Screen Recording"
        case .accessibility:
            return "Privacy & Security › Accessibility (or System & App Protection Override)"
        }
    }

    public var settingsTip: String? {
        switch self {
        case .screenRecording:
            return nil
        case .accessibility:
            return "If macOS asks \"Choose Apps\", click Override System Protections " +
                "so touch & mouse work across all windows."
        }
    }

    public var settingsURLString: String {
        switch self {
        case .screenRecording:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        case .accessibility:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }
    }
}

/// Spec 047 — Snapshot of macOS permission grants polled during onboarding.
public struct OnboardingPermissionSnapshot: Equatable, Sendable {
    public var screenRecording: Bool
    public var accessibility: Bool

    public init(screenRecording: Bool = false, accessibility: Bool = false) {
        self.screenRecording = screenRecording
        self.accessibility = accessibility
    }

    public var allGranted: Bool {
        screenRecording && accessibility
    }

    public var grantedCount: Int {
        (screenRecording ? 1 : 0) + (accessibility ? 1 : 0)
    }

    /// Returns the first missing permission to expand in the UI, or nil when all granted.
    public var activeMissingPermission: OnboardingPermissionKind? {
        if !screenRecording { return .screenRecording }
        if !accessibility { return .accessibility }
        return nil
    }
}

/// Spec 047 — Pairing transport tabs shown on Step 3.
public enum OnboardingPairingMode: String, CaseIterable, Equatable, Sendable {
    case wifi
    case usbCable

    public var label: String {
        switch self {
        case .wifi: return "Wi-Fi (QR / Code)"
        case .usbCable: return "USB-C Cable"
        }
    }
}

/// Spec 047 — Pure-Swift state machine for the macOS Onboarding Wizard.
public struct OnboardingFlowModel: Equatable, Sendable {
    public var step: OnboardingStep
    public var permissions: OnboardingPermissionSnapshot
    public var pairingMode: OnboardingPairingMode
    public var pairedDeviceName: String?
    public var hasAutoAdvancedFromPermissions: Bool

    public init(
        step: OnboardingStep = .welcome,
        permissions: OnboardingPermissionSnapshot = OnboardingPermissionSnapshot(),
        pairingMode: OnboardingPairingMode = .wifi,
        pairedDeviceName: String? = nil,
        hasAutoAdvancedFromPermissions: Bool = false
    ) {
        self.step = step
        self.permissions = permissions
        self.pairingMode = pairingMode
        self.pairedDeviceName = pairedDeviceName
        self.hasAutoAdvancedFromPermissions = hasAutoAdvancedFromPermissions
    }

    public var canGoBack: Bool {
        step.previous != nil
    }

    public var isLastStep: Bool {
        step == .ready
    }

    public var progressFraction: Double {
        let total = Double(OnboardingStep.allCases.count - 1)
        guard total > 0 else { return 1.0 }
        return Double(step.rawValue) / total
    }

    public mutating func advance() {
        if let next = step.next {
            step = next
        }
    }

    public mutating func goBack() {
        if let previous = step.previous {
            step = previous
        }
    }

    public mutating func goTo(_ target: OnboardingStep) {
        step = target
    }

    public mutating func skipPermissions() {
        if step == .permissions {
            step = .pairing
        }
    }

    public mutating func skipPairing() {
        if step == .pairing {
            step = .superpowers
        }
    }

    /// Updates polled permission state. Auto-advances once from `.permissions` to `.pairing`
    /// when both permissions become granted. Returns `true` when auto-advance occurred.
    @discardableResult
    public mutating func updatePermissions(_ snapshot: OnboardingPermissionSnapshot) -> Bool {
        permissions = snapshot
        if step == .permissions && snapshot.allGranted && !hasAutoAdvancedFromPermissions {
            hasAutoAdvancedFromPermissions = true
            step = .pairing
            return true
        }
        return false
    }

    public mutating func markDevicePaired(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        pairedDeviceName = trimmed.isEmpty ? "Android Device" : trimmed
    }
}

/// Spec 047 — Launch policy for deciding whether to show the Onboarding Wizard automatically.
public enum OnboardingPersistencePolicy {
    public static let completedUserDefaultsKey = "duetoo.onboardingCompleted"

    public static func shouldShowOnLaunch(completedFlag: Bool) -> Bool {
        !completedFlag
    }
}
