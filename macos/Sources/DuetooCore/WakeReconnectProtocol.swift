import Foundation

/// Spec 060 — Platform-agnostic Desktop-Initiated Reconnect & Mobile Wake Protocol (`duetoo-wake/v1`).
public enum WakeProtocolConstants {
    public static let version = 1
    public static let defaultUdpPort: UInt16 = 45889
    public static let maxClockSkewMs: Int64 = 60_000
    public static let ackTimeoutSeconds: TimeInterval = 3.5
    public static let decisionTimeoutSeconds: TimeInterval = 25.0
    public static let connectTimeoutSeconds: TimeInterval = 10.0
    public static let retryDelaysSeconds: [TimeInterval] = [0.0, 0.6, 1.4]
}

public enum WakeRequestedMode: String, Codable, Equatable, Sendable {
    case companion
    case extend
    case reverseCast = "reverse_cast"
}

public enum WakeHostOS: String, Codable, Equatable, Sendable {
    case macos
    case windows
    case linux
}

public enum WakeNackReason: String, Codable, Equatable, Sendable {
    case notPaired = "not_paired"
    case invalidSignature = "invalid_signature"
    case busy
}

public enum WakeDecision: String, Codable, Equatable, Sendable {
    case allow
    case declined
    case forgotten
}

public struct WakeRequestPacket: Codable, Equatable, Sendable {
    public let version: Int
    public let type: String
    public let requestId: String
    public let timestampMs: Int64
    public let hostFp: String
    public let hostName: String
    public let hostOs: String
    public let hostIp: String
    public let hostPort: UInt16
    public let replyPort: UInt16
    public let targetDeviceId: String
    public let requestedMode: String
    public let sigB64: String

    enum CodingKeys: String, CodingKey {
        case version = "v"
        case type
        case requestId = "request_id"
        case timestampMs = "timestamp_ms"
        case hostFp = "host_fp"
        case hostName = "host_name"
        case hostOs = "host_os"
        case hostIp = "host_ip"
        case hostPort = "host_port"
        case replyPort = "reply_port"
        case targetDeviceId = "target_device_id"
        case requestedMode = "requested_mode"
        case sigB64 = "sig_b64"
    }

    // swiftlint:disable:next function_parameter_count
    public static func canonicalMessage(
        requestId: String,
        timestampMs: Int64,
        hostFp: String,
        targetDeviceId: String,
        hostIp: String,
        hostPort: UInt16,
        replyPort: UInt16,
        requestedMode: String
    ) -> Data {
        let canonical = [
            "duetoo-wake-v1",
            requestId,
            String(timestampMs),
            hostFp.lowercased(),
            targetDeviceId.lowercased(),
            hostIp.trimmingCharacters(in: .whitespacesAndNewlines),
            String(hostPort),
            String(replyPort),
            requestedMode
        ].joined(separator: "\n")
        return Data(canonical.utf8)
    }

    // swiftlint:disable:next function_parameter_count
    public static func signed(
        crypto: PairingCryptoProvider,
        hostPrivateKey: Data,
        hostPublicKey: Data,
        hostName: String,
        hostOs: WakeHostOS = .macos,
        hostIp: String,
        hostPort: UInt16,
        replyPort: UInt16,
        targetDeviceId: Data,
        requestedMode: WakeRequestedMode = .companion,
        requestId: String = UUID().uuidString.lowercased(),
        timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) throws -> WakeRequestPacket {
        let hostFp = PairingCrypto.hostFingerprint(crypto: crypto, hostPub: hostPublicKey)
            .map { String(format: "%02x", $0) }
            .joined()
        let deviceIdHex = targetDeviceId.map { String(format: "%02x", $0) }.joined()
        let message = canonicalMessage(
            requestId: requestId,
            timestampMs: timestampMs,
            hostFp: hostFp,
            targetDeviceId: deviceIdHex,
            hostIp: hostIp,
            hostPort: hostPort,
            replyPort: replyPort,
            requestedMode: requestedMode.rawValue
        )
        let sig = try crypto.sign(privateKey: hostPrivateKey, message: message)
        return WakeRequestPacket(
            version: WakeProtocolConstants.version,
            type: "wake_request",
            requestId: requestId,
            timestampMs: timestampMs,
            hostFp: hostFp,
            hostName: hostName,
            hostOs: hostOs.rawValue,
            hostIp: hostIp,
            hostPort: hostPort,
            replyPort: replyPort,
            targetDeviceId: deviceIdHex,
            requestedMode: requestedMode.rawValue,
            sigB64: Self.base64UrlEncode(sig)
        )
    }

    public func verify(
        crypto: PairingCryptoProvider,
        hostPublicKey: Data,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> Bool {
        guard version == WakeProtocolConstants.version,
              type == "wake_request",
              abs(nowMs - timestampMs) <= WakeProtocolConstants.maxClockSkewMs,
              let sigBytes = Self.base64UrlDecode(sigB64)
        else {
            return false
        }
        let expectedFp = PairingCrypto.hostFingerprint(crypto: crypto, hostPub: hostPublicKey)
            .map { String(format: "%02x", $0) }
            .joined()
        guard expectedFp == hostFp.lowercased() else {
            return false
        }
        let message = Self.canonicalMessage(
            requestId: requestId,
            timestampMs: timestampMs,
            hostFp: hostFp,
            targetDeviceId: targetDeviceId,
            hostIp: hostIp,
            hostPort: hostPort,
            replyPort: replyPort,
            requestedMode: requestedMode
        )
        return crypto.verify(publicKey: hostPublicKey, message: message, signature: sigBytes)
    }

    public func encodedJSON() throws -> Data {
        try JSONEncoder().encode(self)
    }

    public static func base64UrlEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func base64UrlDecode(_ str: String) -> Data? {
        var b64 = str
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = b64.count % 4
        if remainder > 0 {
            b64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: b64)
    }
}

private struct RawWakeReply: Decodable {
    let version: Int?
    let type: String?
    let requestId: String?
    let deviceId: String?
    let autoApproved: Bool?
    let reason: String?
    let decision: String?

    enum CodingKeys: String, CodingKey {
        case version = "v"
        case type, reason, decision
        case requestId = "request_id"
        case deviceId = "device_id"
        case autoApproved = "auto_approved"
    }
}

public enum WakeReplyPacket: Equatable, Sendable {
    case ack(requestId: String, deviceId: String, autoApproved: Bool)
    case nack(requestId: String, reason: WakeNackReason)
    case decision(requestId: String, decision: WakeDecision)

    public static func decode(from data: Data) -> WakeReplyPacket? {
        guard let raw = try? JSONDecoder().decode(RawWakeReply.self, from: data),
              raw.version == WakeProtocolConstants.version,
              let requestId = raw.requestId, !requestId.isEmpty
        else {
            return nil
        }
        switch raw.type {
        case "wake_ack":
            return .ack(
                requestId: requestId,
                deviceId: raw.deviceId ?? "",
                autoApproved: raw.autoApproved ?? false
            )
        case "wake_nack":
            guard let reasonStr = raw.reason,
                  let reason = WakeNackReason(rawValue: reasonStr)
            else { return nil }
            return .nack(requestId: requestId, reason: reason)
        case "wake_decision":
            guard let decisionStr = raw.decision,
                  let decision = WakeDecision(rawValue: decisionStr)
            else { return nil }
            return .decision(requestId: requestId, decision: decision)
        default:
            return nil
        }
    }
}
