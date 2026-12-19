import Foundation

/// Lifecycle of one file transfer (Spec 021 key entities).
public enum TransferState: Equatable, Sendable {
    case offered
    case awaitingConsent
    case accepted
    case transferring
    case verifying
    case completed
    case declined
    case cancelled
    case interrupted
    case failed(UInt16)
}

public struct TransferSnapshot: Equatable, Sendable {
    public var transferId: Data
    public var streamId: UInt32
    public var sanitizedName: String
    public var fileSize: UInt64
    public var bytesTransferred: UInt64
    public var state: TransferState
    public var direction: ControlPolicyDirection
    public var batchIndex: UInt16
    public var batchCount: UInt16

    public init(
        transferId: Data,
        streamId: UInt32,
        sanitizedName: String,
        fileSize: UInt64,
        bytesTransferred: UInt64,
        state: TransferState,
        direction: ControlPolicyDirection,
        batchIndex: UInt16,
        batchCount: UInt16
    ) {
        self.transferId = transferId
        self.streamId = streamId
        self.sanitizedName = sanitizedName
        self.fileSize = fileSize
        self.bytesTransferred = bytesTransferred
        self.state = state
        self.direction = direction
        self.batchIndex = batchIndex
        self.batchCount = batchCount
    }

    public var progress: Double {
        guard fileSize > 0 else {
            return state == .completed ? 1 : 0
        }
        return min(1, Double(bytesTransferred) / Double(fileSize))
    }
}
