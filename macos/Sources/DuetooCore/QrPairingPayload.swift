import Foundation

/// Parsed `duetoo://pair?…` URI (FR-086).
public struct QrPairingPayload: Equatable, Sendable {
    public var version: Int
    public var address: String
    public var port: Int
    public var hostId: Data
    public var fingerprint: Data
    public var qid: Data
    public var token: Data
    public var ttlSec: Int

    public init(
        version: Int,
        address: String,
        port: Int,
        hostId: Data,
        fingerprint: Data,
        qid: Data,
        token: Data,
        ttlSec: Int
    ) {
        self.version = version
        self.address = address
        self.port = port
        self.hostId = hostId
        self.fingerprint = fingerprint
        self.qid = qid
        self.token = token
        self.ttlSec = ttlSec
    }

    public enum ParseError: Error, Equatable {
        case notDuetooPair
        case unsupportedVersion
        case missingOrInvalidField(String)
    }

    public static func buildURI(
        address: String,
        port: Int = 7100,
        hostId: Data,
        fingerprint: Data,
        qid: Data,
        token: Data,
        ttlSec: Int = 90
    ) -> String {
        let encodedAddress: String
        if address.contains(":") && !address.hasPrefix("[") {
            encodedAddress = "[\(address)]"
        } else {
            encodedAddress = address
        }
        let tokenB64 = base64URL(token)
        return "duetoo://pair?v=2&a=\(encodedAddress)&p=\(port)"
            + "&id=\(hostId.hexString)&fp=\(fingerprint.hexString)"
            + "&qid=\(qid.hexString)&t=\(tokenB64)&e=\(ttlSec)"
    }

    public static func parse(_ uri: String) -> Result<QrPairingPayload, ParseError> {
        guard let components = URLComponents(string: uri),
              components.scheme == "duetoo",
              components.host == "pair" || components.path == "pair"
                || (components.host == nil && components.path.hasPrefix("pair"))
        else {
            // Also accept duetoo://pair?... where host is "pair"
            if uri.hasPrefix("duetoo://pair?") {
                return parseQuery(uri)
            }
            return .failure(.notDuetooPair)
        }
        return parseQuery(uri)
    }

    // Field-by-field validation keeps wire errors precise (FR-086).
    // swiftlint:disable:next cyclomatic_complexity
    private static func parseQuery(_ uri: String) -> Result<QrPairingPayload, ParseError> {
        guard let qIndex = uri.firstIndex(of: "?") else {
            return .failure(.missingOrInvalidField("query"))
        }
        let query = String(uri[uri.index(after: qIndex)...])
        var map: [String: String] = [:]
        for part in query.split(separator: "&") {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { map[kv[0]] = kv[1].removingPercentEncoding ?? kv[1] }
        }
        guard let vStr = map["v"], let version = Int(vStr) else {
            return .failure(.missingOrInvalidField("v"))
        }
        guard version == 2 else { return .failure(.unsupportedVersion) }
        guard let address = map["a"], !address.isEmpty else {
            return .failure(.missingOrInvalidField("a"))
        }
        guard let pStr = map["p"], let port = Int(pStr), port > 0, port < 65536 else {
            return .failure(.missingOrInvalidField("p"))
        }
        guard let hostId = Data(hexString: map["id"] ?? ""), hostId.count == 16 else {
            return .failure(.missingOrInvalidField("id"))
        }
        guard let fp = Data(hexString: map["fp"] ?? ""), fp.count == 16 else {
            return .failure(.missingOrInvalidField("fp"))
        }
        guard let qid = Data(hexString: map["qid"] ?? ""), qid.count == 8 else {
            return .failure(.missingOrInvalidField("qid"))
        }
        guard let tB64 = map["t"], let token = Data(base64URL: tB64), token.count == 16 else {
            return .failure(.missingOrInvalidField("t"))
        }
        let ttl = Int(map["e"] ?? "90") ?? 90
        let cleanedAddress: String
        if address.hasPrefix("["), address.hasSuffix("]") {
            cleanedAddress = String(address.dropFirst().dropLast())
        } else {
            cleanedAddress = address
        }
        return .success(QrPairingPayload(
            version: version,
            address: cleanedAddress,
            port: port,
            hostId: hostId,
            fingerprint: fp,
            qid: qid,
            token: token,
            ttlSec: ttl
        ))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private extension Data {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }

    init?(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count % 2 == 0, !cleaned.isEmpty else { return nil }
        var data = Data(capacity: cleaned.count / 2)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        self = data
    }

    init?(base64URL: String) {
        var padded = base64URL
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let pad = (4 - padded.count % 4) % 4
        padded += String(repeating: "=", count: pad)
        guard let data = Data(base64Encoded: padded) else { return nil }
        self = data
    }
}
