import CryptoKit
import Foundation

/// Why an icon PNG was rejected (content-free).
public enum NotificationIconReject: Error, Equatable, Sendable {
    case tooLarge
    case badSignature
    case badIhdr
    case tooWide
    case tooTall
    case truncated
    case hashMismatch
}

/// Validates notification icon PNGs before decode (Spec 023 §5).
public enum NotificationIconValidator {
    public static let maxDimension = 128
    public static let pngSignature = Data([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A
    ])

    public static func validate(
        png: Data,
        expectedHash: Data?,
        maxIconBytes: UInt16
    ) -> Result<Data, NotificationIconReject> {
        guard png.count <= Int(maxIconBytes) else {
            return .failure(.tooLarge)
        }
        guard png.count >= 24 else {
            return .failure(.truncated)
        }
        guard png.prefix(8).elementsEqual(pngSignature) else {
            return .failure(.badSignature)
        }
        // IHDR: length(4) + type(4) + data(13) starts at offset 8.
        let bytes = [UInt8](png)
        let length = UInt32(bytes[8]) << 24
            | UInt32(bytes[9]) << 16
            | UInt32(bytes[10]) << 8
            | UInt32(bytes[11])
        guard length == 13,
              bytes[12] == 0x49, bytes[13] == 0x48,
              bytes[14] == 0x44, bytes[15] == 0x52
        else {
            return .failure(.badIhdr)
        }
        let width = UInt32(bytes[16]) << 24
            | UInt32(bytes[17]) << 16
            | UInt32(bytes[18]) << 8
            | UInt32(bytes[19])
        let height = UInt32(bytes[20]) << 24
            | UInt32(bytes[21]) << 16
            | UInt32(bytes[22]) << 8
            | UInt32(bytes[23])
        guard width >= 1, width <= UInt32(maxDimension) else {
            return .failure(.tooWide)
        }
        guard height >= 1, height <= UInt32(maxDimension) else {
            return .failure(.tooTall)
        }
        if let expectedHash {
            let actual = AndroidNotificationMessages.iconHash(of: png)
            guard actual == expectedHash else {
                return .failure(.hashMismatch)
            }
        }
        return .success(png)
    }
}
