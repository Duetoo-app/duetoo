import XCTest
import DuetooCore

final class FileNameSanitizerTests: XCTestCase {
    func test_sharedVectors() throws {
        let vectors = try FileTransferVectors.load()
        for row in vectors.sanitizer {
            let input: String
            if let codepoints = row["inputCodepoints"] as? [Int] {
                input = String(codepoints.map { Character(UnicodeScalar($0)!) })
            } else {
                input = row.str("input")
            }
            let expected = row.str("output")
            XCTAssertEqual(
                FileNameSanitizer.sanitize(input),
                expected,
                "input=\(input.debugDescription)"
            )
        }
    }

    func test_idempotent() {
        let samples = [
            "../../../etc/passwd",
            ".bashrc",
            "CON",
            "a:b*c?.txt",
            "report\u{202E}gpj.exe",
            "café.txt",
            ""
        ]
        for sample in samples {
            let once = FileNameSanitizer.sanitize(sample)
            XCTAssertEqual(FileNameSanitizer.sanitize(once), once)
        }
    }

    func test_properties() {
        let samples = [
            "a/b\\c",
            "..",
            ".hidden",
            "x\0y",
            String(repeating: "あ", count: 200)
        ]
        for sample in samples {
            let out = FileNameSanitizer.sanitize(sample)
            XCTAssertFalse(out.contains("/"))
            XCTAssertFalse(out.contains("\\"))
            XCTAssertFalse(out.contains("\0"))
            XCTAssertNotEqual(out, "..")
            XCTAssertFalse(out.hasPrefix("."))
            XCTAssertFalse(out.isEmpty)
            XCTAssertLessThanOrEqual(out.utf8.count, 255)
        }
    }

    func test_uniqueness() {
        let existing = Set([
            "report.pdf",
            "report (1).pdf",
            "report (2).pdf"
        ])
        XCTAssertEqual(
            FileNameSanitizer.uniqueName("report.pdf", taken: existing),
            "report (3).pdf"
        )
        XCTAssertEqual(
            FileNameSanitizer.uniqueName("notes", taken: ["notes"]),
            "notes (1)"
        )
    }

    func test_riskClassification() throws {
        let vectors = try FileTransferVectors.load()
        for row in vectors.risk {
            let name = row.str("name")
            let risky = row.bool("risky")
            XCTAssertEqual(
                FileNameSanitizer.isRiskyExecutable(name),
                risky,
                name
            )
        }
    }
}
