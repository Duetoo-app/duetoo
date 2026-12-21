import DuetooCore
import Foundation

/// Persists each paired device's preferred relative display arrangement position
/// in `UserDefaults`, keyed by the device ID hex string.
enum SavedDisplayPlacementStore {
    private static let keyPrefix = "duetoo.displayPlacement."

    static func save(_ placement: DisplayArrangementGeometry.SavedPlacement, for deviceId: Data) {
        guard let data = try? JSONEncoder().encode(placement) else { return }
        UserDefaults.standard.set(data, forKey: key(for: deviceId))
    }

    static func load(for deviceId: Data) -> DisplayArrangementGeometry.SavedPlacement? {
        guard let data = UserDefaults.standard.data(forKey: key(for: deviceId)) else { return nil }
        return try? JSONDecoder().decode(DisplayArrangementGeometry.SavedPlacement.self, from: data)
    }

    private static func key(for deviceId: Data) -> String {
        keyPrefix + deviceId.map { String(format: "%02x", $0) }.joined()
    }
}
