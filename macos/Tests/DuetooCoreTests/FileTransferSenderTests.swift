import XCTest
import CryptoKit
import DuetooCore

final class FileTransferSenderTests: XCTestCase {
    func test_offerAcceptChunkFinish() {
        let payload = Data(repeating: 0x41, count: 40_000)
        let source = MemoryFileSource(payload: payload)
        let sender = FileTransferSender(
            files: [
                .init(source: source, name: "a.bin", mime: "application/octet-stream")
            ],
            batchId: Data(repeating: 3, count: 8),
            hasherFactory: FakeHasherFactory()
        )
        let offerOut = sender.startNext(streamId: 2, now: 0)!
        guard case .offer(let offer, 2) = offerOut.first else {
            return XCTFail("expected offer")
        }
        XCTAssertEqual(offer.fileSize, UInt64(payload.count))
        let accept = FileAccept(
            transferId: offer.transferId,
            resumeOffset: 0,
            prefixHash: nil
        )
        let startOut = sender.handle(
            ControlMessage(
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: FileTransferMessageType.accept,
                streamId: 2,
                body: accept.encode()!
            ),
            now: 1
        )
        XCTAssertEqual(startOut, [.start(FileStart(offset: 0), streamId: 2)])
        sender.onCredit(bytes: UInt32(FileTransferLimits.chunkSize * 2))
        var sent = Data()
        var finished: FileFinish?
        for _ in 0..<10 {
            let tick = sender.tick(now: 2, videoUnhealthy: false)
            for item in tick {
                switch item {
                case .data(let chunk, _):
                    sent.append(chunk)
                case .finish(let finish, _):
                    finished = finish
                default:
                    break
                }
            }
            if finished != nil { break }
            sender.onCredit(bytes: UInt32(FileTransferLimits.chunkSize))
        }
        XCTAssertEqual(sent, payload)
        XCTAssertEqual(finished?.sha256, Data(SHA256.hash(data: payload)))
        XCTAssertEqual(finished?.totalSize, UInt64(payload.count))
    }

    func test_everyDataRecordFitsTheBulkRecordCap() {
        let payload = Data(repeating: 0x42, count: 100_000)
        let sender = FileTransferSender(
            files: [.init(source: MemoryFileSource(payload: payload), name: "a.bin", mime: "")],
            batchId: Data(repeating: 3, count: 8),
            hasherFactory: FakeHasherFactory()
        )
        guard case .offer(let offer, 2) = sender.startNext(streamId: 2, now: 0)!.first! else {
            return XCTFail("expected offer")
        }
        _ = sender.handle(
            ControlMessage(
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: FileTransferMessageType.accept,
                streamId: 2,
                body: FileAccept(transferId: offer.transferId, resumeOffset: 0, prefixHash: nil).encode()!
            ),
            now: 1
        )
        var chunks = 0
        for _ in 0..<20 {
            sender.onCredit(bytes: UInt32(FileTransferLimits.chunkSize * 2))
            for item in sender.tick(now: 2, videoUnhealthy: false) {
                guard case .data(let chunk, let streamId) = item else { continue }
                let message = FileTransferCodec.dataMessage(streamId: streamId, chunk: chunk)!
                let recordBytes = message.encode().count + TransportCrypto.overhead + 8
                // A bulk record over the scheduler cap is silently refused at enqueue.
                XCTAssertLessThanOrEqual(recordBytes, 32 * 1024)
                chunks += 1
            }
        }
        XCTAssertGreaterThan(chunks, 0)
    }

    func test_neverSendsBeyondCredit() {
        let payload = Data(repeating: 1, count: 100)
        let source = MemoryFileSource(payload: payload)
        let sender = FileTransferSender(
            files: [.init(source: source, name: "a.bin", mime: "")],
            hasherFactory: FakeHasherFactory()
        )
        let offer = sender.startNext(streamId: 2, now: 0)!.first!
        guard case .offer(let body, _) = offer else { return XCTFail() }
        _ = sender.handle(
            ControlMessage(
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: FileTransferMessageType.accept,
                streamId: 2,
                body: FileAccept(
                    transferId: body.transferId,
                    resumeOffset: 0,
                    prefixHash: nil
                ).encode()!
            ),
            now: 1
        )
        let noCredit = sender.tick(now: 2, videoUnhealthy: false)
        XCTAssertTrue(noCredit.filter {
            if case .data = $0 { return true }
            return false
        }.isEmpty)
        sender.onCredit(bytes: 10)
        let partial = sender.tick(now: 3, videoUnhealthy: false)
        let dataCount = partial.compactMap { item -> Int? in
            if case .data(let d, _) = item { return d.count }
            return nil
        }.reduce(0, +)
        XCTAssertLessThanOrEqual(dataCount, 10)
    }

    func test_declineStopsBatch() {
        let a = MemoryFileSource(payload: Data([1]))
        let b = MemoryFileSource(payload: Data([2]))
        let sender = FileTransferSender(
            files: [
                .init(source: a, name: "a", mime: ""),
                .init(source: b, name: "b", mime: "")
            ],
            hasherFactory: FakeHasherFactory()
        )
        let offer = sender.startNext(streamId: 2, now: 0)!.first!
        guard case .offer(let body, _) = offer else { return XCTFail() }
        _ = sender.handle(
            ControlMessage(
                flags: [.endStream],
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: FileTransferMessageType.decline,
                streamId: 2,
                body: FileDecline(code: FileTransferErrorCode.declinedByUser).encode()
            ),
            now: 1
        )
        XCTAssertEqual(sender.state, .declined)
        XCTAssertNil(sender.startNext(streamId: 4, now: 2))
        _ = body
    }

    func test_sourceChangedAbortsWithoutFinish() {
        let source = MemoryFileSource(payload: Data(repeating: 1, count: 10))
        let sender = FileTransferSender(
            files: [.init(source: source, name: "a", mime: "")],
            hasherFactory: FakeHasherFactory()
        )
        let offer = sender.startNext(streamId: 2, now: 0)!.first!
        guard case .offer(let body, _) = offer else { return XCTFail() }
        _ = sender.handle(
            ControlMessage(
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: FileTransferMessageType.accept,
                streamId: 2,
                body: FileAccept(
                    transferId: body.transferId,
                    resumeOffset: 0,
                    prefixHash: nil
                ).encode()!
            ),
            now: 1
        )
        sender.onCredit(bytes: 100)
        source.changed = true
        let out = sender.tick(now: 2, videoUnhealthy: false)
        XCTAssertTrue(out.contains {
            if case .reset(_, FileTransferErrorCode.sourceUnavailable) = $0 {
                return true
            }
            return false
        })
        XCTAssertFalse(out.contains {
            if case .finish = $0 { return true }
            return false
        })
    }

    func test_oversizedNeverOffered() {
        let source = MemoryFileSource(payload: Data([1]))
        source.sizeOverride = FileTransferLimits.maxFileSize + 1
        let sender = FileTransferSender(
            files: [.init(source: source, name: "a", mime: "")],
            hasherFactory: FakeHasherFactory(),
            peerMaxFileSize: FileTransferLimits.maxFileSize
        )
        XCTAssertNil(sender.startNext(streamId: 2, now: 0))
    }
}
