import Foundation

/// Strips unsafe controls and caps visible length (Spec 023 §4.2).
public enum NotificationSanitizer {
    public static let maxTitleVisible = 120
    public static let maxBodyVisible = 400

    public static func sanitize(
        _ text: String,
        maxVisible: Int
    ) -> String {
        let stripped = text.unicodeScalars.compactMap { scalar -> Character? in
            if isAllowedControl(scalar) {
                return Character(scalar)
            }
            if isForbiddenControl(scalar) {
                return nil
            }
            return Character(scalar)
        }
        let collapsed = collapseNewlines(String(stripped))
        return truncateVisible(collapsed, maxVisible: maxVisible)
    }

    public static func sanitizeTitle(_ text: String) -> String {
        sanitize(text, maxVisible: maxTitleVisible)
    }

    public static func sanitizeBody(_ text: String) -> String {
        sanitize(text, maxVisible: maxBodyVisible)
    }

    private static func isAllowedControl(
        _ scalar: Unicode.Scalar
    ) -> Bool {
        scalar == "\n"
    }

    private static func isForbiddenControl(
        _ scalar: Unicode.Scalar
    ) -> Bool {
        let value = scalar.value
        // C0 except TAB/LF/CR handled below; drop TAB/CR too except LF.
        if value < 0x20 { return value != 0x0A }
        if value == 0x7F { return true }
        // C1 controls
        if (0x80...0x9F).contains(value) { return true }
        // Bidi overrides / isolates
        if (0x202A...0x202E).contains(value) { return true }
        if (0x2066...0x2069).contains(value) { return true }
        return false
    }

    private static func collapseNewlines(_ text: String) -> String {
        var result = ""
        var newlineRun = 0
        for character in text {
            if character == "\n" {
                newlineRun += 1
                if newlineRun <= 3 {
                    result.append(character)
                }
            } else {
                newlineRun = 0
                result.append(character)
            }
        }
        return result
    }

    private static func truncateVisible(
        _ text: String,
        maxVisible: Int
    ) -> String {
        guard maxVisible >= 0 else { return "" }
        if text.count <= maxVisible { return text }
        let end = text.index(
            text.startIndex,
            offsetBy: maxVisible
        )
        return String(text[..<end])
    }
}
