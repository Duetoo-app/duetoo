import XCTest
import CryptoKit
import DuetooCore

final class FileTransferReceiverTests: XCTestCase {
    private var sink: MemoryFileSink!
    private var prompter: RecordingPrompter!
    private var journal: InMemoryJournalStore!
    private var receiver: FileTransferReceiver!

    override func setUp() {
        sink = MemoryFileSink()
        prompter = RecordingPrompter()
        journal = InMemoryJournalStore()
        receiver = FileTransferReceiver(
            deviceId: Data([9]),
            peerParams: .defaults,
            resumeNegotiated: true,
            sink: sink,
            hasherFactory: FakeHasherFactory(),
            freeSpace: FixedFreeSpace(UInt64.max),
            prompter: prompter,
            journal: journal
        )
    }

    func test_happyPathZeroByte() {
        let offer = makeOffer(name: "empty.bin", size: 0)
        let offerMsg = FileTransferCodec.offerMessage(streamId: 2, offer: offer)
        XCTAssertTrue(receiver.handle(offerMsg, now: 0).isEmpty)
        let acceptOut = receiver.resolvePrompt(.accept, streamId: 2, now: 1)
        XCTAssertTrue(acceptOut.contains {
            if case .accept = $0 { return true }
            return false
        })
        _ = receiver.handle(
            ControlMessage(
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: FileTransferMessageType.start,
                streamId: 2,
                body: FileStart(offset: 0).encode()
            ),
            now: 2
        )
        let digest = Data(SHA256.hash(data: Data()))
        let finish = FileFinish(totalSize: 0, sha256: digest)!
        let result = receiver.handle(
            ControlMessage(
                flags: [.endStream],
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: FileTransferMessageType.finish,
                streamId: 2,
                body: finish.encode()!
            ),
            now: 3
        )
        XCTAssertEqual(result.last, .result(FileResult(code: 0), streamId: 2))
        XCTAssertEqual(sink.publishedName, "empty.bin")
    }

    func test_happyPathChunksAndCreditAfterWrite() throws {
        let vectors = try FileTransferVectors.load()
        let chunk0 = (vectors.messages["dataChunk0"] as? [String: Any] ?? [:]).hex("bodyHex")
        let chunk1 = (vectors.messages["dataChunk1"] as? [String: Any] ?? [:]).hex("bodyHex")
        let finishBody = (vectors.messages["finish"] as? [String: Any] ?? [:]).hex("bodyHex")
        let size = UInt64(chunk0.count + chunk1.count)
        let offer = makeOffer(name: "sample.bin", size: size)
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 2, offer: offer), now: 0)
        _ = receiver.resolvePrompt(.accept, streamId: 2, now: 1)
        _ = receiver.handle(
            ControlMessage(
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: FileTransferMessageType.start,
                streamId: 2,
                body: FileStart(offset: 0).encode()
            ),
            now: 2
        )
        let c0 = receiver.handle(
            FileTransferCodec.dataMessage(streamId: 2, chunk: chunk0)!,
            now: 3
        )
        XCTAssertEqual(
            c0,
            [.grantCredit(streamId: 2, bytes: UInt32(chunk0.count))]
        )
        let c1 = receiver.handle(
            FileTransferCodec.dataMessage(streamId: 2, chunk: chunk1)!,
            now: 4
        )
        XCTAssertEqual(
            c1,
            [.grantCredit(streamId: 2, bytes: UInt32(chunk1.count))]
        )
        let done = receiver.handle(
            ControlMessage(
                flags: [.endStream],
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: FileTransferMessageType.finish,
                streamId: 2,
                body: finishBody
            ),
            now: 5
        )
        XCTAssertEqual(done, [.result(FileResult(code: 0), streamId: 2)])
        XCTAssertEqual(sink.publishedName, "sample.bin")
        XCTAssertEqual(Data(SHA256.hash(data: sink.bytes)), Data(SHA256.hash(data: chunk0 + chunk1)))
    }

    func test_fileTooLargeAndNoSpaceAndBusy() {
        var large = makeOffer(name: "big.bin", size: FileTransferLimits.maxFileSize + 1)
        var out = receiver.handle(
            FileTransferCodec.offerMessage(streamId: 2, offer: large),
            now: 0
        )
        XCTAssertEqual(
            out.first,
            .decline(
                FileDecline(code: FileTransferErrorCode.fileTooLarge),
                streamId: 2
            )
        )

        receiver = FileTransferReceiver(
            deviceId: Data([9]),
            peerParams: .defaults,
            resumeNegotiated: false,
            sink: sink,
            hasherFactory: FakeHasherFactory(),
            freeSpace: FixedFreeSpace(10),
            prompter: prompter,
            journal: journal
        )
        out = receiver.handle(
            FileTransferCodec.offerMessage(streamId: 2, offer: makeOffer(name: "a", size: 100)),
            now: 0
        )
        XCTAssertEqual(
            out.first,
            .decline(FileDecline(code: FileTransferErrorCode.noSpace), streamId: 2)
        )
    }

    func test_declineTimeoutAndRateLimit() {
        let offer = makeOffer(name: "a.pdf", size: 10)
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 2, offer: offer), now: 0)
        let timed = receiver.tick(now: FileTransferLimits.promptTimeoutMs)
        XCTAssertEqual(
            timed.first,
            .decline(
                FileDecline(code: FileTransferErrorCode.declinedByUser),
                streamId: 2
            )
        )
        for index in 0..<3 {
            let stream = UInt32(4 + index * 2)
            _ = receiver.handle(
                FileTransferCodec.offerMessage(
                    streamId: stream,
                    offer: makeOffer(name: "x\(index).bin", size: 1, batchIndex: 0)
                ),
                now: 1000 + index
            )
            _ = receiver.resolvePrompt(.decline, streamId: stream, now: 1000 + index)
        }
        let blocked = receiver.handle(
            FileTransferCodec.offerMessage(
                streamId: 20,
                offer: makeOffer(name: "z.bin", size: 1)
            ),
            now: 2000
        )
        XCTAssertEqual(
            blocked.first,
            .decline(
                FileDecline(code: FileTransferErrorCode.rateLimited),
                streamId: 20
            )
        )
    }

    func test_hashMismatchAbortsPartial() {
        let payload = Data("hello".utf8)
        let offer = makeOffer(name: "h.txt", size: UInt64(payload.count))
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 2, offer: offer), now: 0)
        _ = receiver.resolvePrompt(.accept, streamId: 2, now: 1)
        _ = receiver.handle(
            ControlMessage(
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: FileTransferMessageType.start,
                streamId: 2,
                body: FileStart(offset: 0).encode()
            ),
            now: 2
        )
        _ = receiver.handle(
            FileTransferCodec.dataMessage(streamId: 2, chunk: payload)!,
            now: 3
        )
        let bad = FileFinish(
            totalSize: UInt64(payload.count),
            sha256: Data(repeating: 7, count: 32)
        )!
        let out = receiver.handle(
            ControlMessage(
                flags: [.endStream],
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: FileTransferMessageType.finish,
                streamId: 2,
                body: bad.encode()!
            ),
            now: 4
        )
        XCTAssertEqual(
            out,
            [.result(FileResult(code: FileTransferErrorCode.hashMismatch), streamId: 2)]
        )
        XCTAssertTrue(sink.aborted)
        XCTAssertNil(sink.publishedName)
    }

    private func makeOffer(
        name: String,
        size: UInt64,
        batchIndex: UInt16 = 0,
        batchCount: UInt16 = 1
    ) -> FileOffer {
        FileOffer(
            transferId: Data(repeating: 1, count: 16),
            batchId: Data(repeating: 2, count: 8),
            batchIndex: batchIndex,
            batchCount: batchCount,
            batchTotalSize: size,
            fileSize: size,
            modifiedMillis: 0,
            hashAlgo: 1,
            flags: 0,
            name: name,
            mime: ""
        )
    }
}

extension FileFinish {
    init?(totalSize: UInt64, sha256: Data) {
        self.init(totalSize: totalSize, hashAlgo: 1, sha256: sha256)
        if encode() == nil { return nil }
    }
}
