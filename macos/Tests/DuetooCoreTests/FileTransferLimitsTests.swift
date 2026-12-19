import XCTest
import DuetooCore

final class FileTransferLimitsTests: XCTestCase {
    func test_defaultsMatchFixture() throws {
        let vectors = try FileTransferVectors.load()
        let limits = vectors.limits
        XCTAssertEqual(FileTransferLimits.maxFileSize, UInt64(limits.int("maxFileSize")))
        XCTAssertEqual(FileTransferLimits.maxBatchFiles, limits.int("maxBatchFiles"))
        XCTAssertEqual(
            FileTransferLimits.maxBatchTotalSize,
            UInt64(limits.int("maxBatchTotalSize"))
        )
        XCTAssertEqual(FileTransferLimits.maxNameBytes, limits.int("maxNameBytes"))
        XCTAssertEqual(
            FileTransferLimits.maxConcurrentIncoming,
            limits.int("maxConcurrentIncoming")
        )
        XCTAssertEqual(FileTransferLimits.maxPendingOffers, limits.int("maxPendingOffers"))
        XCTAssertEqual(FileTransferLimits.promptTimeoutMs, limits.int("promptTimeoutMs"))
        XCTAssertEqual(FileTransferLimits.declineWindowMs, limits.int("declineWindowMs"))
        XCTAssertEqual(
            FileTransferLimits.declinesBeforeBlock,
            limits.int("declinesBeforeBlock")
        )
        XCTAssertEqual(
            FileTransferLimits.freeSpaceReserveMin,
            UInt64(limits.int("freeSpaceReserveMin"))
        )
        XCTAssertEqual(
            FileTransferLimits.freeSpaceReservePercent,
            limits.int("freeSpaceReservePercent")
        )
        XCTAssertEqual(FileTransferLimits.journalTtlMs, limits.int("journalTtlMs"))
        XCTAssertEqual(FileTransferLimits.chunkSize, limits.int("chunkSize"))
        XCTAssertEqual(FileTransferLimits.readAheadChunks, limits.int("readAheadChunks"))
        XCTAssertEqual(
            FileTransferLimits.streamWindowTopUp,
            UInt32(limits.int("streamWindowTopUp"))
        )
        XCTAssertEqual(
            FileTransferLimits.connectionWindowTopUp,
            UInt32(limits.int("connectionWindowTopUp"))
        )
        XCTAssertEqual(
            FileTransferLimits.maxInflightUnwritten,
            limits.int("maxInflightUnwritten")
        )
        XCTAssertEqual(FileTransferLimits.batchForgetMs, limits.int("batchForgetMs"))
    }

    func test_freeSpaceReserve() {
        let twoGiB: UInt64 = 2 * 1024 * 1024 * 1024
        // 5% via integer /20 exceeds the 64 MiB floor.
        XCTAssertEqual(
            FileTransferLimits.freeSpaceNeeded(fileSize: twoGiB),
            twoGiB + twoGiB / 20
        )
        // 5% of 100 MiB = 5 MiB < 64 MiB → reserve 64 MiB
        XCTAssertEqual(
            FileTransferLimits.freeSpaceNeeded(fileSize: 100 * 1024 * 1024),
            100 * 1024 * 1024 + 64 * 1024 * 1024
        )
    }
}
