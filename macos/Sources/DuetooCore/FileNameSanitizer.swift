import Foundation

/// Shared Spec 021 section 7.1 name sanitizer (receiver-enforced).
public enum FileNameSanitizer {
    private static let reserved: Set<String> = {
        var names: Set<String> = ["CON", "PRN", "AUX", "NUL"]
        for index in 1...9 {
            names.insert("COM\(index)")
            names.insert("LPT\(index)")
        }
        return names
    }()

    private static let riskyExtensions: Set<String> = [
        "app", "pkg", "dmg", "command", "sh", "scpt", "jar", "apk", "exe", "bat"
    ]

    /// Sanitizes a peer-supplied name hint into a safe final basename.
    public static func sanitize(_ raw: String) -> String {
        let normalized = raw.precomposedStringWithCanonicalMapping
        let lastComponent = normalized
            .split(whereSeparator: { $0 == "/" || $0 == "\\" })
            .map(String.init)
            .last ?? ""
        var filtered = filterScalars(lastComponent)
        while filtered.hasPrefix(".") || filtered.hasPrefix(" ") {
            filtered.removeFirst()
        }
        while filtered.hasSuffix(".") || filtered.hasSuffix(" ") {
            filtered.removeLast()
        }
        let stem = filtered.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map(String.init) ?? filtered
        if reserved.contains(stem.uppercased()) {
            filtered = "_" + filtered
        }
        filtered = truncate(filtered, maxBytes: FileTransferLimits.maxNameBytes)
        return filtered.isEmpty ? "file" : filtered
    }

    private static func filterScalars(_ lastComponent: String) -> String {
        var filtered = String()
        filtered.reserveCapacity(lastComponent.count)
        for scalar in lastComponent.unicodeScalars {
            guard let character = allowedCharacter(scalar) else { continue }
            filtered.append(character)
        }
        return filtered
    }

    private static func allowedCharacter(_ scalar: Unicode.Scalar) -> Character? {
        let value = scalar.value
        if value <= 0x1F || (0x7F...0x9F).contains(value) { return nil }
        if value == 0x2028 || value == 0x2029 { return nil }
        if (0x200B...0x200D).contains(value) || value == 0xFEFF { return nil }
        if value == 0x200E || value == 0x200F { return nil }
        if (0x202A...0x202E).contains(value) { return nil }
        if (0x2066...0x2069).contains(value) { return nil }
        let character = Character(scalar)
        switch character {
        case "<", ">", ":", "\"", "|", "?", "*":
            return "_"
        default:
            return character
        }
    }

    /// `name (n).ext` uniqueness against an existing set of basenames.
    public static func uniqueName(_ desired: String, taken: Set<String>) -> String {
        if !taken.contains(desired) { return desired }
        let (stem, ext) = splitExtension(desired)
        for index in 1...FileTransferLimits.maxUniqueSuffix {
            let candidate = ext.isEmpty
                ? "\(stem) (\(index))"
                : "\(stem) (\(index)).\(ext)"
            if !taken.contains(candidate) { return candidate }
        }
        let suffix = String(UUID().uuidString.prefix(8))
        return ext.isEmpty ? "\(stem)-\(suffix)" : "\(stem)-\(suffix).\(ext)"
    }

    /// True when the **last** extension is an executable-type risk.
    public static func isRiskyExecutable(_ name: String) -> Bool {
        let ext = splitExtension(name).1.lowercased()
        return riskyExtensions.contains(ext)
    }

    private static func splitExtension(_ name: String) -> (String, String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else {
            return (name, "")
        }
        let stem = String(name[..<dot])
        let ext = String(name[name.index(after: dot)...])
        return (stem, ext)
    }

    private static func truncate(_ name: String, maxBytes: Int) -> String {
        let utf8Count = name.utf8.count
        guard utf8Count > maxBytes else { return name }
        let (stem, ext) = splitExtension(name)
        var extensionBytes = Array(ext.utf8)
        if extensionBytes.count > 16 {
            extensionBytes = Array(prefixScalars(ext, maxBytes: 16).utf8)
        }
        let extensionText = extensionBytes.isEmpty
            ? ""
            : "." + String(bytes: extensionBytes, encoding: .utf8)!
        let budget = maxBytes - extensionText.utf8.count
        guard budget > 0 else {
            return prefixScalars(name, maxBytes: maxBytes)
        }
        return prefixScalars(stem, maxBytes: budget) + extensionText
    }

    private static func prefixScalars(_ text: String, maxBytes: Int) -> String {
        var data = Data()
        for character in text {
            let encoded = Data(String(character).utf8)
            if data.count + encoded.count > maxBytes { break }
            data.append(encoded)
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
