import Foundation

/// Host-side one-shot QR pairing session (memory only; FR-085).
public struct QrPairingSession: Equatable, Sendable {
    public var qid: Data
    public var qrToken: Data
    public var deadlineNanos: UInt64
    public var used: Bool

    public init(qid: Data, qrToken: Data, deadlineNanos: UInt64, used: Bool = false) {
        self.qid = qid
        self.qrToken = qrToken
        self.deadlineNanos = deadlineNanos
        self.used = used
    }

    public func isActive(now: UInt64) -> Bool {
        !used && now < deadlineNanos
    }
}

public final class QrPairingSessionStore {
    public private(set) var active: QrPairingSession?
    private let limits: PairingLimits
    private let crypto: PairingCryptoProvider

    public init(crypto: PairingCryptoProvider, limits: PairingLimits = .default) {
        self.crypto = crypto
        self.limits = limits
    }

    @discardableResult
    public func create(now: UInt64) -> QrPairingSession {
        invalidate()
        let session = QrPairingSession(
            qid: crypto.randomBytes(8),
            qrToken: crypto.randomBytes(16),
            deadlineNanos: now &+ limits.qrTokenSeconds * 1_000_000_000
        )
        active = session
        return session
    }

    public func invalidate() {
        if var current = active {
            current.qrToken = Data(repeating: 0, count: current.qrToken.count)
            current.used = true
            active = nil
        }
    }

    public enum ConsumeResult: Equatable {
        case ok(token: Data)
        case invalid
        case expired
    }

    /// Peek the token for HMAC verification without burning the session (FR-085).
    public func peekToken(qid: Data, now: UInt64) -> ConsumeResult {
        guard let session = active else { return .expired }
        guard session.qid == qid else { return .invalid }
        if session.used { return .invalid }
        if now >= session.deadlineNanos {
            invalidate()
            return .expired
        }
        return .ok(token: session.qrToken)
    }

    /// Mark the active session used after a successful proof (FR-085 / FR-090).
    public func commit(qid: Data) {
        guard let session = active, session.qid == qid else { return }
        invalidate()
    }

    /// Legacy helper: peek then immediately commit (tests / callers that
    /// already verified out-of-band). Prefer peekToken + commit.
    public func consume(qid: Data, now: UInt64) -> ConsumeResult {
        let peeked = peekToken(qid: qid, now: now)
        if case .ok = peeked {
            commit(qid: qid)
        }
        return peeked
    }

    public func peekActive(now: UInt64) -> QrPairingSession? {
        guard let session = active, session.isActive(now: now) else {
            if let session = active, now >= session.deadlineNanos {
                invalidate()
            }
            return nil
        }
        return session
    }
}
