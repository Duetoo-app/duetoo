import XCTest
import DuetooCore

final class FileTransferMessagesTests: XCTestCase {
    private var vectors: FileTransferVectors!

    override func setUpWithError() throws {
        vectors = try FileTransferVectors.load()
    }

    func test_errorCodesMatchFixture() {
        let codes = vectors.codes
        XCTAssertEqual(FileTransferErrorCode.ok, UInt16(codes.int("ok")))
        XCTAssertEqual(
            FileTransferErrorCode.declinedByUser,
            UInt16(codes.int("declined_by_user"))
        )
        XCTAssertEqual(
            FileTransferErrorCode.fileTooLarge,
            UInt16(codes.int("file_too_large"))
        )
        XCTAssertEqual(FileTransferErrorCode.noSpace, UInt16(codes.int("no_space")))
        XCTAssertEqual(FileTransferErrorCode.busy, UInt16(codes.int("busy")))
        XCTAssertEqual(
            FileTransferErrorCode.rateLimited,
            UInt16(codes.int("rate_limited"))
        )
        XCTAssertEqual(
            FileTransferErrorCode.hashMismatch,
            UInt16(codes.int("hash_mismatch"))
        )
        XCTAssertEqual(FileTransferErrorCode.ioError, UInt16(codes.int("io_error")))
        XCTAssertEqual(
            FileTransferErrorCode.sourceUnavailable,
            UInt16(codes.int("source_unavailable"))
        )
        XCTAssertEqual(
            FileTransferErrorCode.sizeMismatch,
            UInt16(codes.int("size_mismatch"))
        )
        XCTAssertEqual(
            FileTransferErrorCode.batchViolation,
            UInt16(codes.int("batch_violation"))
        )
        XCTAssertEqual(
            FileTransferErrorCode.resumeRejected,
            UInt16(codes.int("resume_rejected"))
        )
        XCTAssertEqual(
            FileTransferErrorCode.filesDisabled,
            UInt16(codes.int("files_disabled"))
        )
    }

    func test_offerRoundTripMatchesFixture() {
        let row = vectors.messages["offer"] as? [String: Any] ?? [:]
        let body = row.hex("bodyHex")
        let offer = FileOffer.decode(body)
        XCTAssertNotNil(offer)
        guard let offer else { return }
        XCTAssertEqual(offer.encode(), body)
        XCTAssertEqual(offer.batchIndex, 0)
        XCTAssertEqual(offer.batchCount, 1)
        XCTAssertEqual(offer.fileSize, 4_200_000)
        XCTAssertEqual(offer.hashAlgo, 1)
        XCTAssertEqual(offer.name, "report.pdf")
        XCTAssertEqual(offer.mime, "application/pdf")
        XCTAssertFalse(offer.resumeOfEarlierAttempt)
    }

    func test_offerBounds() {
        let base = FileOffer(
            transferId: Data(repeating: 1, count: 16),
            batchId: Data(repeating: 2, count: 16),
            batchIndex: 0,
            batchCount: 1,
            batchTotalSize: 10,
            fileSize: 10,
            modifiedMillis: 0,
            hashAlgo: 1,
            flags: 0,
            name: "a",
            mime: ""
        )
        XCTAssertNotNil(FileOffer.decode(base.encode()))

        var bad = base
        bad.name = ""
        XCTAssertNil(FileOffer.decode(bad.encode()))

        bad = base
        bad.name = String(repeating: "a", count: 256)
        XCTAssertNil(FileOffer.decode(bad.encode()))

        bad = base
        bad.mime = String(repeating: "m", count: 128)
        XCTAssertNil(FileOffer.decode(bad.encode()))

        bad = base
        bad.batchCount = 0
        XCTAssertNil(FileOffer.decode(bad.encode()))

        bad = base
        bad.batchCount = 101
        XCTAssertNil(FileOffer.decode(bad.encode()))

        bad = base
        bad.batchIndex = 1
        bad.batchCount = 1
        XCTAssertNil(FileOffer.decode(bad.encode()))

        bad = base
        bad.hashAlgo = 2
        XCTAssertNil(FileOffer.decode(bad.encode()))

        var truncated = base.encode()
        truncated.removeLast()
        XCTAssertNil(FileOffer.decode(truncated))

        var trailing = base.encode()
        trailing.append(0)
        XCTAssertNil(FileOffer.decode(trailing))
    }

    func test_acceptWithAndWithoutPrefixHash() {
        let acceptRow = vectors.messages["accept"] as? [String: Any] ?? [:]
        let accept = FileAccept.decode(acceptRow.hex("bodyHex"))
        XCTAssertEqual(accept?.resumeOffset, 0)
        XCTAssertNil(accept?.prefixHash)

        let resumeRow = vectors.messages["acceptResume"] as? [String: Any] ?? [:]
        let resume = FileAccept.decode(resumeRow.hex("bodyHex"))
        XCTAssertEqual(resume?.resumeOffset, UInt64(resumeRow.int("resumeOffset")))
        XCTAssertEqual(resume?.prefixHash, resumeRow.hex("prefixHashHex"))
        XCTAssertEqual(resume?.encode(), resumeRow.hex("bodyHex"))

        // prefixHash required iff offset > 0
        let id = Data(repeating: 9, count: 16)
        XCTAssertNil(FileAccept(transferId: id, resumeOffset: 1, prefixHash: nil).encode())
        XCTAssertNil(
            FileAccept(
                transferId: id,
                resumeOffset: 0,
                prefixHash: Data(repeating: 1, count: 32)
            ).encode()
        )
    }

    func test_dataBounds() {
        XCTAssertNil(FileTransferCodec.encodeData(Data()))
        XCTAssertNotNil(FileTransferCodec.encodeData(Data([1])))
        XCTAssertNotNil(
            FileTransferCodec.encodeData(Data(repeating: 1, count: 32_768))
        )
        XCTAssertNil(
            FileTransferCodec.encodeData(Data(repeating: 1, count: 32_769))
        )
    }

    func test_finishAndResultRoundTrip() {
        let finishRow = vectors.messages["finish"] as? [String: Any] ?? [:]
        let finish = FileFinish.decode(finishRow.hex("bodyHex"))
        XCTAssertEqual(finish?.totalSize, UInt64(finishRow.int("totalSize")))
        XCTAssertEqual(finish?.sha256, finishRow.hex("sha256Hex"))
        XCTAssertEqual(finish?.encode(), finishRow.hex("bodyHex"))

        let emptyRow = vectors.messages["finishEmpty"] as? [String: Any] ?? [:]
        XCTAssertEqual(
            FileFinish.decode(emptyRow.hex("bodyHex"))?.sha256,
            emptyRow.hex("sha256Hex")
        )

        let ok = FileResult.decode(
            (vectors.messages["resultOk"] as? [String: Any] ?? [:]).hex("bodyHex")
        )
        XCTAssertEqual(ok?.code, 0)

        let mismatch = FileResult.decode(
            (vectors.messages["resultHashMismatch"] as? [String: Any] ?? [:])
                .hex("bodyHex")
        )
        XCTAssertEqual(mismatch?.code, FileTransferErrorCode.hashMismatch)
    }

    func test_declineAndStart() {
        let decline = FileDecline.decode(
            (vectors.messages["decline"] as? [String: Any] ?? [:]).hex("bodyHex")
        )
        XCTAssertEqual(decline?.code, FileTransferErrorCode.declinedByUser)

        let start = FileStart.decode(
            (vectors.messages["start"] as? [String: Any] ?? [:]).hex("bodyHex")
        )
        XCTAssertEqual(start?.offset, 0)

        let resume = FileStart.decode(
            (vectors.messages["startResume"] as? [String: Any] ?? [:]).hex("bodyHex")
        )
        XCTAssertEqual(
            resume?.offset,
            UInt64(
                (vectors.messages["startResume"] as? [String: Any] ?? [:]).int("offset")
            )
        )
    }

    func test_invalidUtf8NameRejected() {
        var body = (vectors.messages["offer"] as? [String: Any] ?? [:]).hex("bodyHex")
        // name starts at offset 56; corrupt one byte of "report.pdf"
        let bytes = [UInt8](body)
        var mutable = bytes
        mutable[56] = 0xFF
        body = Data(mutable)
        XCTAssertNil(FileOffer.decode(body))
    }
}

final class FileTransferParamsTests: XCTestCase {
    func test_tlvRoundTrip() throws {
        let vectors = try FileTransferVectors.load()
        let params = vectors.params
        let decoded = FileTransferParams.decode(params.hex("defaultsHex"))
        XCTAssertEqual(decoded.maxFileSize, UInt64(params.int("maxFileSize")))
        XCTAssertEqual(
            decoded.maxConcurrentIncoming,
            UInt8(params.int("maxConcurrentIncoming"))
        )
        XCTAssertEqual(decoded.featureFlags, UInt8(params.int("featureFlags")))
        XCTAssertTrue(decoded.resumeSupported)
        XCTAssertEqual(decoded.encode().count, 16)
        XCTAssertEqual(decoded.encode(), params.hex("defaultsHex"))
    }

    func test_unknownTagSkippedAndMissingDefaults() {
        let empty = FileTransferParams.decode(Data())
        XCTAssertEqual(empty, .defaults)

        let vectors = try! FileTransferVectors.load()
        let withUnknown = FileTransferParams.decode(
            vectors.params.hex("unknownTagSkippedHex")
        )
        XCTAssertEqual(withUnknown, .defaults)

        // Oversize params blob is still parseable up to what fits; trailing
        // incomplete tag is ignored.
        let oversize = FileTransferParams.decode(vectors.params.hex("oversizeHex"))
        XCTAssertEqual(oversize.maxFileSize, FileTransferParams.defaults.maxFileSize)
    }

    func test_duplicateTagKeepsFirst() {
        var data = Data([0x02, 1, 3, 0x02, 1, 9])
        let params = FileTransferParams.decode(data)
        XCTAssertEqual(params.maxConcurrentIncoming, 3)
        _ = data
    }
}
