import Foundation

/// Bonjour TXT schema for `_duetoo._tcp` discovery (Spec 017).
///
/// Keys are display metadata only — spoofable on the LAN. Trust still
/// requires Spec 012 SAS/QR + TrustRecord binding.
public enum DiscoveryTxt {
    public static let schemaVersion = 1
    public static let maxNameBytes = 63

    public static let keyDisplayName = "dn"
    public static let keyHostId = "id"
    public static let keyVersion = "v"

    /// Build the TXT map advertised by the host.
    public static func encode(
        displayName: String,
        hostIdHex: String,
        version: Int = schemaVersion
    ) -> [String: String] {
        [
            keyDisplayName: truncateUTF8(displayName, maxBytes: maxNameBytes),
            keyHostId: hostIdHex.lowercased(),
            keyVersion: String(version)
        ]
    }

    /// Resolve the user-visible label: TXT `dn` → instance name → endpoint.
    public static func displayName(
        txt: [String: String],
        instanceName: String,
        endpoint: String
    ) -> String {
        if let dn = txt[keyDisplayName]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !dn.isEmpty {
            return dn
        }
        let instance = instanceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !instance.isEmpty {
            return instance
        }
        return endpoint
    }

    /// DNS-SD instance name: trimmed, length-capped, fallback `Duetoo`.
    public static func sanitizeInstanceName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Duetoo" }
        let capped = truncateUTF8(trimmed, maxBytes: maxNameBytes)
        return capped.isEmpty ? "Duetoo" : capped
    }

    /// Lowercase hex of a 16-byte host fingerprint.
    public static func hostIdHex(fingerprint: Data) -> String {
        fingerprint.map { String(format: "%02x", $0) }.joined()
    }

    /// Truncate to at most `maxBytes` UTF-8 bytes without splitting a scalar.
    public static func truncateUTF8(_ string: String, maxBytes: Int) -> String {
        guard maxBytes > 0 else { return "" }
        if string.utf8.count <= maxBytes { return string }
        var end = string.endIndex
        var result = string
        while result.utf8.count > maxBytes && end > string.startIndex {
            end = string.index(before: end)
            result = String(string[..<end])
        }
        return result
    }
}
