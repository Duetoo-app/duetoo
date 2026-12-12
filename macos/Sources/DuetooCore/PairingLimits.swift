import Foundation

/// All pairing / pre-auth budgets in one value (FR-050 / §5.4).
public struct PairingLimits: Equatable, Sendable {
    public var pairingWindowSeconds: UInt64
    public var pendingRequestSeconds: UInt64
    public var maxCodeAttempts: Int
    public var initialLockoutSeconds: UInt64
    public var maxLockoutSeconds: UInt64
    public var failedAuthPerWindow: Int
    public var failedAuthWindowSeconds: UInt64
    public var failedAuthBlockSeconds: UInt64
    public var preAuthTimeoutSeconds: UInt64
    public var maxUnauthenticatedSockets: Int
    public var maxUnauthenticatedPerAddress: Int
    public var preAuthByteBudget: Int
    public var maxPendingPairingRequests: Int
    public var maxTrustedDevices: Int
    public var maxDeviceNameBytes: Int
    public var maxDautPayload: Int
    // Revision 2
    public var incomingPromptTimeoutSeconds: UInt64
    public var incomingQueueMax: Int
    public var incomingQueueWaitSeconds: UInt64
    public var incomingDeclineCooldownSeconds: UInt64
    public var incomingPromptRateMax: Int
    public var incomingPromptRateWindowSeconds: UInt64
    public var qrTokenSeconds: UInt64
    public var qrProofFailuresPerWindow: Int
    public var qrProofFailureWindowSeconds: UInt64
    public var qrProofBlockSeconds: UInt64
    public var waitingForStreamOverlayMillis: UInt64

    public init(
        pairingWindowSeconds: UInt64 = 120,
        pendingRequestSeconds: UInt64 = 60,
        maxCodeAttempts: Int = 3,
        initialLockoutSeconds: UInt64 = 60,
        maxLockoutSeconds: UInt64 = 15 * 60,
        failedAuthPerWindow: Int = 5,
        failedAuthWindowSeconds: UInt64 = 60,
        failedAuthBlockSeconds: UInt64 = 5 * 60,
        preAuthTimeoutSeconds: UInt64 = 10,
        maxUnauthenticatedSockets: Int = 4,
        maxUnauthenticatedPerAddress: Int = 2,
        preAuthByteBudget: Int = 2048,
        maxPendingPairingRequests: Int = 1,
        maxTrustedDevices: Int = 32,
        maxDeviceNameBytes: Int = 32,
        maxDautPayload: Int = 512,
        incomingPromptTimeoutSeconds: UInt64 = 30,
        incomingQueueMax: Int = 3,
        incomingQueueWaitSeconds: UInt64 = 90,
        incomingDeclineCooldownSeconds: UInt64 = 60,
        incomingPromptRateMax: Int = 6,
        incomingPromptRateWindowSeconds: UInt64 = 60,
        qrTokenSeconds: UInt64 = 90,
        qrProofFailuresPerWindow: Int = 5,
        qrProofFailureWindowSeconds: UInt64 = 60,
        qrProofBlockSeconds: UInt64 = 5 * 60,
        waitingForStreamOverlayMillis: UInt64 = 700
    ) {
        self.pairingWindowSeconds = pairingWindowSeconds
        self.pendingRequestSeconds = pendingRequestSeconds
        self.maxCodeAttempts = maxCodeAttempts
        self.initialLockoutSeconds = initialLockoutSeconds
        self.maxLockoutSeconds = maxLockoutSeconds
        self.failedAuthPerWindow = failedAuthPerWindow
        self.failedAuthWindowSeconds = failedAuthWindowSeconds
        self.failedAuthBlockSeconds = failedAuthBlockSeconds
        self.preAuthTimeoutSeconds = preAuthTimeoutSeconds
        self.maxUnauthenticatedSockets = maxUnauthenticatedSockets
        self.maxUnauthenticatedPerAddress = maxUnauthenticatedPerAddress
        self.preAuthByteBudget = preAuthByteBudget
        self.maxPendingPairingRequests = maxPendingPairingRequests
        self.maxTrustedDevices = maxTrustedDevices
        self.maxDeviceNameBytes = maxDeviceNameBytes
        self.maxDautPayload = maxDautPayload
        self.incomingPromptTimeoutSeconds = incomingPromptTimeoutSeconds
        self.incomingQueueMax = incomingQueueMax
        self.incomingQueueWaitSeconds = incomingQueueWaitSeconds
        self.incomingDeclineCooldownSeconds = incomingDeclineCooldownSeconds
        self.incomingPromptRateMax = incomingPromptRateMax
        self.incomingPromptRateWindowSeconds = incomingPromptRateWindowSeconds
        self.qrTokenSeconds = qrTokenSeconds
        self.qrProofFailuresPerWindow = qrProofFailuresPerWindow
        self.qrProofFailureWindowSeconds = qrProofFailureWindowSeconds
        self.qrProofBlockSeconds = qrProofBlockSeconds
        self.waitingForStreamOverlayMillis = waitingForStreamOverlayMillis
    }

    public static let `default` = PairingLimits()
}
