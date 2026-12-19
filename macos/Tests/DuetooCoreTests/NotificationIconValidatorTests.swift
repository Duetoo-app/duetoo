import XCTest
@testable import DuetooCore

/// T-23-16: PNG signature, IHDR ≤128², size, garbage, hash mismatch.
final class NotificationIconValidatorTests: XCTestCase {
    private let png1x1 = Data([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82
    ])

    func test_validPngAccepted() {
        let result = NotificationIconValidator.validate(
            png: png1x1,
            expectedHash: AndroidNotificationMessages.iconHash(of: png1x1),
            maxIconBytes: 16_384
        )
        XCTAssertEqual(result, .success(png1x1))
    }

    func test_rejectsBadSignature() {
        var bad = png1x1
        bad[0] = 0x00
        XCTAssertEqual(
            NotificationIconValidator.validate(
                png: bad,
                expectedHash: nil,
                maxIconBytes: 16_384
            ),
            .failure(.badSignature)
        )
    }

    func test_rejectsOversizedBytes() {
        XCTAssertEqual(
            NotificationIconValidator.validate(
                png: png1x1,
                expectedHash: nil,
                maxIconBytes: 8
            ),
            .failure(.tooLarge)
        )
    }

    func test_rejectsTruncated() {
        XCTAssertEqual(
            NotificationIconValidator.validate(
                png: Data(png1x1.prefix(12)),
                expectedHash: nil,
                maxIconBytes: 16_384
            ),
            .failure(.truncated)
        )
    }

    func test_rejectsGarbage() {
        XCTAssertEqual(
            NotificationIconValidator.validate(
                png: Data(repeating: 0xFF, count: 40),
                expectedHash: nil,
                maxIconBytes: 16_384
            ),
            .failure(.badSignature)
        )
    }

    func test_rejectsHashMismatch() {
        XCTAssertEqual(
            NotificationIconValidator.validate(
                png: png1x1,
                expectedHash: Data(repeating: 0xAB, count: 8),
                maxIconBytes: 16_384
            ),
            .failure(.hashMismatch)
        )
    }

    func test_rejectsDimensionsOver128() {
        var wide = png1x1
        // width at bytes 16..19 → 256
        wide[16] = 0
        wide[17] = 0
        wide[18] = 1
        wide[19] = 0
        XCTAssertEqual(
            NotificationIconValidator.validate(
                png: wide,
                expectedHash: nil,
                maxIconBytes: 16_384
            ),
            .failure(.tooWide)
        )
    }
}
