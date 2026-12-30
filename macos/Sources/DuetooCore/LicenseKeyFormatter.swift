import Foundation

/// Spec 055 — Pure-Swift normalizer & validator for Duetoo buy-once license keys.
public enum LicenseKeyFormatter {
    public static let pricingURLString = "https://duetoo-landing.vercel.app/#pricing"

    public static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    public static func isPlausibleKey(_ raw: String) -> Bool {
        let key = normalize(raw)
        guard key.count >= 8, key.count <= 64, !key.contains(" ") else {
            return false
        }
        return key.unicodeScalars.allSatisfy { scalar in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_"
        }
    }
}
