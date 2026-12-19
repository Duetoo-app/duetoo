import XCTest
import CryptoKit
@testable import DuetooCore

private final class FailingFileSink: FileSink {
    var failCreate = false
    var failTruncate = false
    var failReopen = false
    var failReadPrefix = false
    var failWrite = false
    var failPublish = false
    var bytes = Data()
    var durableOffset: UInt64 = 0

    func create(nameHint: String, transferId: Data) throws {
        if failCreate { throw NSError(domain: "sink", code: 1) }
        bytes = Data()
        durableOffset = 0
    }

    func write(offset: UInt64, bytes chunk: Data) throws {
        if failWrite { throw NSError(domain: "sink", code: 2) }
        let start = Int(offset)
        if bytes.count < start + chunk.count {
            bytes.append(Data(count: start + chunk.count - bytes.count))
        }
        bytes.replaceSubrange(start..<(start + chunk.count), with: chunk)
        durableOffset = UInt64(bytes.count)
    }

    func truncate(to offset: UInt64) throws {
        if failTruncate { throw NSError(domain: "sink", code: 3) }
        if offset < bytes.count {
            bytes = bytes.prefix(Int(offset))
        }
        durableOffset = offset
    }

    func publish(finalName: String) throws -> String {
        if failPublish { throw NSError(domain: "sink", code: 4) }
        return finalName
    }

    func abort() {
        bytes = Data()
        durableOffset = 0
    }

    func reopen(bytesDurable: UInt64) throws {
        if failReopen { throw NSError(domain: "sink", code: 5) }
    }

    func readPrefix(length: UInt64) throws -> Data {
        if failReadPrefix { throw NSError(domain: "sink", code: 6) }
        return Data(bytes.prefix(Int(length)))
    }
}

final class FileTransferHandlerCoverageTests: XCTestCase {
    private let deviceId = Data(repeating: 0x42, count: 16)

    private func makeSettings() -> FileTransferSettings {
        FileTransferSettings(store: InMemoryFileTransferSettingsStore())
    }

    private func makeDispatcher(
        handler: FileTransferHandler,
        settings: FileTransferSettings,
        clock: @escaping () -> Int = { 1_000 }
    ) -> ControlDispatcher {
        let registry = ControlPolicyRegistry()
        registry.register(
            capabilityId: ControlCapabilityId.fileTransfer,
            policy: FileTransferPolicy(settings: settings)
        )
        let dispatcher = ControlDispatcher(
            side: .host,
            deviceId: deviceId,
            permission: .control,
            registry: registry,
            handlers: [handler],
            clock: clock
        )
        dispatcher.start()
        _ = dispatcher.drainOutbound()
        let peerCaps = CapsMessage(entries: [
            .core(),
            CapabilityEntry(
                id: ControlCapabilityId.fileTransfer,
                maxRevision: 1,
                roles: [.send, .receive],
                params: FileTransferParams.defaults.encode()
            )
        ])
        let capsMsg = ControlMessage(
            flags: [.mustUnderstand],
            capabilityId: ControlCapabilityId.core,
            messageType: CoreMessageType.caps,
            body: peerCaps.encode() ?? Data()
        )
        dispatcher.receive(capsMsg.encode())
        _ = dispatcher.drainOutbound()
        return dispatcher
    }

    private func makeOffer(
        transferId: Data = Data(repeating: 0xAA, count: 16),
        batchId: Data = Data(repeating: 0xBB, count: 8),
        batchIndex: UInt16 = 0,
        batchCount: UInt16 = 1,
        batchTotalSize: UInt64 = 10,
        fileSize: UInt64 = 10,
        flags: UInt8 = 0,
        name: String = "photo.jpg"
    ) -> FileOffer {
        FileOffer(
            transferId: transferId,
            batchId: batchId,
            batchIndex: batchIndex,
            batchCount: batchCount,
            batchTotalSize: batchTotalSize,
            fileSize: fileSize,
            modifiedMillis: 100,
            hashAlgo: 1,
            flags: flags,
            name: name,
            mime: "image/jpeg"
        )
    }

    private func creditBody(_ bytes: UInt32) -> Data {
        var data = Data()
        data.appendBigEndian(bytes)
        return data
    }

    // MARK: - FileTransferSettings & FileTransferPorts

    func test_fileTransferSettings_andConsentPromptRequest() {
        let store = InMemoryFileTransferSettingsStore()
        let settings = FileTransferSettings(store: store)
        let rec = TrustRecord(deviceId: deviceId, devicePub: Data(repeating: 1, count: 65), name: "P", permission: .control, createdAt: 1)
        settings.setTrustLookup { _ in rec }
        settings.setEnabled(false, deviceId: deviceId, epoch: rec.epoch)
        XCTAssertFalse(settings.isEnabled(deviceId: deviceId))
        settings.forget(deviceId: deviceId)
        XCTAssertTrue(settings.isEnabled(deviceId: deviceId))

        let req = ConsentPromptRequest(
            deviceLabel: "Pixel",
            sanitizedNames: ["a.txt"],
            fileCount: 1,
            totalSize: 10,
            risky: false,
            now: 500
        )
        XCTAssertEqual(req.deviceLabel, "Pixel")
    }

    // MARK: - FileTransferHandler

    func test_handler_beforeNegotiationAndUnsupportedType() {
        let settings = makeSettings()
        let handler = FileTransferHandler(
            settings: settings,
            sinkFactory: { MemoryFileSink() },
            hasherFactory: FakeHasherFactory(),
            freeSpace: FixedFreeSpace(1_000_000_000),
            prompter: RecordingPrompter(),
            journal: InMemoryJournalStore()
        )
        XCTAssertFalse(AlwaysHealthyVideo().isUnhealthy(now: 123))
        let registry = ControlPolicyRegistry()
        let dispatcher = ControlDispatcher(
            side: .host,
            deviceId: deviceId,
            permission: .control,
            registry: registry,
            handlers: [handler],
            clock: { 0 }
        )
        let offerMsg = FileTransferCodec.offerMessage(streamId: 1, offer: makeOffer())
        XCTAssertEqual(handler.handle(offerMsg, context: dispatcher), .handled)
        let acceptMsg = ControlMessage(
            capabilityId: ControlCapabilityId.fileTransfer,
            messageType: FileTransferMessageType.accept,
            streamId: 1,
            body: Data()
        )
        XCTAssertEqual(handler.handle(acceptMsg, context: dispatcher), .handled)
        let unknownMsg = ControlMessage(
            capabilityId: ControlCapabilityId.fileTransfer,
            messageType: 0x99,
            streamId: 1,
            body: Data()
        )
        XCTAssertEqual(handler.handle(unknownMsg, context: dispatcher), .unsupportedType)
        handler.offerFiles(
            [FileTransferSender.LocalFile(source: MemoryFileSource(payload: Data("hi".utf8)), name: "a.txt", mime: "text/plain")],
            context: dispatcher
        )
        XCTAssertNil(handler.sender)
        XCTAssertTrue(handler.transferSnapshots().isEmpty)
    }

    func test_handler_inboundHappyPathAndSnapshots() {
        let sink = MemoryFileSink()
        let prompter = RecordingPrompter()
        let journal = InMemoryJournalStore()
        let settings = makeSettings()
        let handler = FileTransferHandler(
            settings: settings,
            sinkFactory: { sink },
            hasherFactory: FakeHasherFactory(),
            freeSpace: FixedFreeSpace(1_000_000_000),
            prompter: prompter,
            journal: journal,
            deviceLabel: "Pixel 9"
        )
        let dispatcher = makeDispatcher(handler: handler, settings: settings, clock: { 1_000 })

        let payload = Data("hello world!".utf8)
        let offer = makeOffer(batchTotalSize: UInt64(payload.count), fileSize: UInt64(payload.count))
        let offerMsg = FileTransferCodec.offerMessage(streamId: 2, offer: offer)
        XCTAssertEqual(handler.handle(offerMsg, context: dispatcher), .handled)

        let awaitingSnaps = handler.transferSnapshots()
        XCTAssertEqual(awaitingSnaps.count, 1)
        XCTAssertEqual(awaitingSnaps[0].state, .awaitingConsent)
        XCTAssertEqual(awaitingSnaps[0].direction, .inbound)

        prompter.lastRespond?(.accept)
        handler.pump(context: dispatcher)
        XCTAssertFalse(dispatcher.drainOutbound().isEmpty)

        let startMsg = ControlMessage(
            capabilityId: ControlCapabilityId.fileTransfer,
            messageType: FileTransferMessageType.start,
            streamId: 2,
            body: FileStart(offset: 0).encode()
        )
        XCTAssertEqual(handler.handle(startMsg, context: dispatcher), .handled)

        let dataMsg = FileTransferCodec.dataMessage(streamId: 2, chunk: payload)!
        XCTAssertEqual(handler.handle(dataMsg, context: dispatcher), .handled)

        let sha = Data(SHA256.hash(data: payload))
        let finishMsg = ControlMessage(
            flags: [.endStream],
            capabilityId: ControlCapabilityId.fileTransfer,
            messageType: FileTransferMessageType.finish,
            streamId: 2,
            body: FileFinish(totalSize: UInt64(payload.count), sha256: sha).encode()!
        )
        XCTAssertEqual(handler.handle(finishMsg, context: dispatcher), .handled)
        XCTAssertEqual(sink.publishedName, "photo.jpg")
        XCTAssertEqual(sink.bytes, payload)
        XCTAssertFalse(dispatcher.drainOutbound().isEmpty)
    }

    func test_handler_outboundHappyPathAndSyncCreditAndSnapshots() {
        let health = ToggleVideoHealth()
        let settings = makeSettings()
        let handler = FileTransferHandler(
            settings: settings,
            sinkFactory: { MemoryFileSink() },
            hasherFactory: FakeHasherFactory(),
            freeSpace: FixedFreeSpace(1_000_000_000),
            prompter: RecordingPrompter(),
            journal: InMemoryJournalStore(),
            videoHealth: health
        )
        let dispatcher = makeDispatcher(handler: handler, settings: settings, clock: { 1_000 })

        let payload = Data("outbound payload bytes".utf8)
        let source = MemoryFileSource(payload: payload)
        handler.offerFiles(
            [FileTransferSender.LocalFile(source: source, name: "doc.txt", mime: "text/plain")],
            context: dispatcher
        )
        guard let sender = handler.sender,
              let streamId = sender.streamId,
              let transferId = sender.transferId else {
            return XCTFail("expected active sender")
        }
        _ = dispatcher.drainOutbound()

        let snaps = handler.transferSnapshots()
        XCTAssertEqual(snaps.count, 1)
        XCTAssertEqual(snaps[0].direction, .outbound)
        XCTAssertEqual(snaps[0].sanitizedName, "doc.txt")

        let accept = FileAccept(transferId: transferId, resumeOffset: 0, prefixHash: nil)
        let acceptMsg = ControlMessage(
            capabilityId: ControlCapabilityId.fileTransfer,
            messageType: FileTransferMessageType.accept,
            streamId: streamId,
            body: accept.encode()!
        )
        XCTAssertEqual(handler.handle(acceptMsg, context: dispatcher), .handled)
        _ = dispatcher.drainOutbound()

        let streamCredit = ControlMessage(
            capabilityId: ControlCapabilityId.core,
            messageType: CoreMessageType.credit,
            streamId: streamId,
            body: creditBody(65_536)
        )
        let connCredit = ControlMessage(
            capabilityId: ControlCapabilityId.core,
            messageType: CoreMessageType.credit,
            streamId: 0,
            body: creditBody(65_536)
        )
        dispatcher.receive(streamCredit.encode())
        dispatcher.receive(connCredit.encode())

        handler.pump(context: dispatcher)
        XCTAssertFalse(dispatcher.drainOutbound().isEmpty)
        XCTAssertEqual(sender.bytesSent, UInt64(payload.count))

        let resultMsg = ControlMessage(
            flags: [.endStream],
            capabilityId: ControlCapabilityId.fileTransfer,
            messageType: FileTransferMessageType.result,
            streamId: streamId,
            body: FileResult(code: 0).encode()
        )
        XCTAssertEqual(handler.handle(resultMsg, context: dispatcher), .handled)
        XCTAssertEqual(sender.state, .completed)
    }

    func test_handler_cancelResetPolicyAndClosePaths() {
        let prompter = RecordingPrompter()
        let journal = InMemoryJournalStore()
        let settings = makeSettings()
        let handler = FileTransferHandler(
            settings: settings,
            sinkFactory: { MemoryFileSink() },
            hasherFactory: FakeHasherFactory(),
            freeSpace: FixedFreeSpace(1_000_000_000),
            prompter: prompter,
            journal: journal
        )
        let dispatcher = makeDispatcher(handler: handler, settings: settings)

        handler.offerFiles(
            [FileTransferSender.LocalFile(source: MemoryFileSource(payload: Data("abc".utf8)), name: "a.bin", mime: "application/octet-stream")],
            context: dispatcher
        )
        _ = handler.handle(FileTransferCodec.offerMessage(streamId: 2, offer: makeOffer(fileSize: 3)), context: dispatcher)
        _ = dispatcher.drainOutbound()

        handler.stateDidChange(.policy(allowed: false), context: dispatcher)
        XCTAssertFalse(dispatcher.drainOutbound().isEmpty)

        handler.stateDidChange(.channel(.failed(.violations)), context: dispatcher)
        XCTAssertNil(handler.sender)
        XCTAssertNil(handler.receiver?.active)

        handler.offerFiles(
            [FileTransferSender.LocalFile(source: MemoryFileSource(payload: Data("abc".utf8)), name: "b.bin", mime: "application/octet-stream")],
            context: dispatcher
        )
        let s2 = handler.sender!.streamId!
        handler.streamDidReset(streamId: s2, code: ControlErrorCode.cancelledByUser, origin: .remote)
        XCTAssertNil(handler.sender)

        handler.offerFiles(
            [FileTransferSender.LocalFile(source: MemoryFileSource(payload: Data("abc".utf8)), name: "c.bin", mime: "application/octet-stream")],
            context: dispatcher
        )
        _ = handler.handle(FileTransferCodec.offerMessage(streamId: 4, offer: makeOffer(fileSize: 3)), context: dispatcher)
        handler.cancelActive(context: dispatcher)
        XCTAssertNil(handler.sender)
        XCTAssertNil(handler.receiver?.active)
        XCTAssertFalse(dispatcher.drainOutbound().isEmpty)

        handler.sessionDidClose(.userDisconnect)
        handler.sessionDidClose(.revoked)
    }

    // MARK: - FileTransferReceiver edge cases

    func test_receiver_edgeCasesAndErrorPaths() {
        let sink = FailingFileSink()
        let prompter = RecordingPrompter()
        let journal = InMemoryJournalStore()
        let receiver = FileTransferReceiver(
            deviceId: deviceId,
            peerParams: .defaults,
            resumeNegotiated: true,
            sink: sink,
            hasherFactory: FakeHasherFactory(),
            freeSpace: FixedFreeSpace(1_000_000_000),
            prompter: prompter,
            journal: journal
        )

        XCTAssertTrue(receiver.handle(
            ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: 0xEE, streamId: 1, body: Data()),
            now: 0
        ).isEmpty)

        XCTAssertTrue(receiver.cancel(now: 0).isEmpty)

        let badOffer = receiver.handle(
            ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.offer, streamId: 1, body: Data([0x01])),
            now: 0
        )
        XCTAssertEqual(badOffer, [.reset(streamId: 1, code: ControlErrorCode.badMessage)])

        let unacceptedLater = makeOffer(batchIndex: 1, batchCount: 2, batchTotalSize: 20, fileSize: 10)
        let laterOut = receiver.handle(FileTransferCodec.offerMessage(streamId: 2, offer: unacceptedLater), now: 10)
        if case .decline(let d, streamId: 2) = laterOut.first {
            XCTAssertEqual(d.code, FileTransferErrorCode.batchViolation)
        } else {
            XCTFail("expected batchViolation decline")
        }

        let badBatch = makeOffer(batchIndex: 0, batchCount: 0, batchTotalSize: 10, fileSize: 10)
        let badBatchOut = receiver.handle(FileTransferCodec.offerMessage(streamId: 3, offer: badBatch), now: 20)
        XCTAssertEqual(badBatchOut, [.reset(streamId: 3, code: ControlErrorCode.badMessage)])

        // Direct FileBatchTracker edge cases (unaccepted reuse, index mismatch, runningSize overflow)
        var tracker = FileBatchTracker()
        let bId = Data(repeating: 0xEE, count: 8)
        XCTAssertNil(tracker.validateOffer(deviceId: deviceId, offer: makeOffer(batchId: bId, batchIndex: 0, batchCount: 3, batchTotalSize: 10, fileSize: 6), now: 1))
        XCTAssertEqual(tracker.validateOffer(deviceId: deviceId, offer: makeOffer(batchId: bId, batchIndex: 1, batchCount: 3, batchTotalSize: 10, fileSize: 2), now: 2), FileTransferErrorCode.batchViolation)
        tracker.markAccepted(deviceId: deviceId, batchId: bId, now: 3)
        // Running size overflow (6 + 5 > 10)
        XCTAssertEqual(tracker.validateOffer(deviceId: deviceId, offer: makeOffer(batchId: bId, batchIndex: 1, batchCount: 3, batchTotalSize: 10, fileSize: 5), now: 4), FileTransferErrorCode.batchViolation)
        // Index mismatch on a new accepted batch
        let bId2 = Data(repeating: 0xEF, count: 8)
        XCTAssertNil(tracker.validateOffer(deviceId: deviceId, offer: makeOffer(batchId: bId2, batchIndex: 0, batchCount: 3, batchTotalSize: 10, fileSize: 2), now: 5))
        tracker.markAccepted(deviceId: deviceId, batchId: bId2, now: 6)
        XCTAssertEqual(tracker.validateOffer(deviceId: deviceId, offer: makeOffer(batchId: bId2, batchIndex: 2, batchCount: 3, batchTotalSize: 10, fileSize: 2), now: 7), FileTransferErrorCode.batchViolation)

        let o1 = makeOffer(batchId: Data(repeating: 1, count: 8), fileSize: 5)
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 4, offer: o1), now: 100)
        let o2 = makeOffer(transferId: Data(repeating: 2, count: 16), batchId: Data(repeating: 2, count: 8), fileSize: 5)
        let busyOut = receiver.handle(FileTransferCodec.offerMessage(streamId: 5, offer: o2), now: 110)
        if case .decline(let d, streamId: 5) = busyOut.first {
            XCTAssertEqual(d.code, FileTransferErrorCode.busy)
        } else {
            XCTFail("expected busy decline")
        }

        let timeoutOut = receiver.tick(now: 100 + FileTransferLimits.promptTimeoutMs)
        if case .decline(let d, streamId: 4) = timeoutOut.first {
            XCTAssertEqual(d.code, FileTransferErrorCode.declinedByUser)
        } else {
            XCTFail("expected timeout decline")
        }

        sink.failCreate = true
        let o3 = makeOffer(transferId: Data(repeating: 3, count: 16), batchId: Data(repeating: 3, count: 8), fileSize: 5)
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 6, offer: o3), now: 200)
        let ioOut = receiver.resolvePrompt(.accept, streamId: 6, now: 201)
        if case .decline(let d, streamId: 6) = ioOut.first {
            XCTAssertEqual(d.code, FileTransferErrorCode.ioError)
        } else {
            XCTFail("expected ioError decline")
        }
        sink.failCreate = false

        let resumeTid = Data(repeating: 4, count: 16)
        let resumeBid = Data(repeating: 4, count: 8)
        journal.upsert(FileTransferJournalEntry(
            deviceId: deviceId,
            transferId: resumeTid,
            batchId: resumeBid,
            batchIndex: 0,
            batchCount: 1,
            batchTotalSize: 10,
            sanitizedName: "a.bin",
            fileSize: 10,
            bytesDurable: 4,
            createdAtMs: 250
        ))
        sink.failReopen = true
        let resumeOffer = makeOffer(transferId: resumeTid, batchId: resumeBid, fileSize: 10, flags: 1)
        let resOut = receiver.handle(FileTransferCodec.offerMessage(streamId: 7, offer: resumeOffer), now: 260)
        if case .decline(let d, streamId: 7) = resOut.first {
            XCTAssertEqual(d.code, FileTransferErrorCode.resumeRejected)
        } else {
            XCTFail("expected resumeRejected")
        }
        sink.failReopen = false
    }

    func test_receiver_dataStartFinishErrorPathsAndBatchSecondFile() {
        let sink = FailingFileSink()
        let prompter = RecordingPrompter()
        let journal = InMemoryJournalStore()
        let receiver = FileTransferReceiver(
            deviceId: deviceId,
            peerParams: .defaults,
            resumeNegotiated: true,
            sink: sink,
            hasherFactory: FakeHasherFactory(),
            freeSpace: FixedFreeSpace(1_000_000_000),
            prompter: prompter,
            journal: journal
        )

        XCTAssertEqual(
            receiver.handle(ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.start, streamId: 1, body: FileStart(offset: 0).encode()), now: 0),
            [.reset(streamId: 1, code: ControlErrorCode.badMessage)]
        )
        XCTAssertEqual(
            receiver.handle(ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.data, streamId: 1, body: Data([1])), now: 0),
            [.reset(streamId: 1, code: ControlErrorCode.badMessage)]
        )
        XCTAssertEqual(
            receiver.handle(ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.finish, streamId: 1, body: Data()), now: 0),
            [.reset(streamId: 1, code: ControlErrorCode.badMessage)]
        )

        let bid = Data(repeating: 9, count: 8)
        let o1 = makeOffer(transferId: Data(repeating: 1, count: 16), batchId: bid, batchIndex: 0, batchCount: 2, batchTotalSize: 8, fileSize: 4)
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 10, offer: o1), now: 100)
        _ = receiver.resolvePrompt(.accept, streamId: 10, now: 101)

        _ = receiver.handle(FileTransferCodec.dataMessage(streamId: 10, chunk: Data("ab".utf8))!, now: 102)
        _ = receiver.handle(ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.start, streamId: 10, body: FileStart(offset: 0).encode()), now: 103)
        XCTAssertEqual(receiver.active?.received, 0)

        let emptyOut = receiver.handle(ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.data, streamId: 10, body: Data()), now: 104)
        XCTAssertEqual(receiver.lastResultCode, FileTransferErrorCode.sizeMismatch)
        XCTAssertFalse(emptyOut.isEmpty)

        let o2 = makeOffer(transferId: Data(repeating: 2, count: 16), batchId: bid, batchIndex: 1, batchCount: 2, batchTotalSize: 8, fileSize: 4)
        let autoOut = receiver.handle(FileTransferCodec.offerMessage(streamId: 11, offer: o2), now: 110)
        if case .accept = autoOut.first {} else { XCTFail("expected auto-accept for batch file 2") }

        _ = receiver.handle(FileTransferCodec.dataMessage(streamId: 11, chunk: Data("12345".utf8))!, now: 111)
        XCTAssertEqual(receiver.lastResultCode, FileTransferErrorCode.sizeMismatch)

        let o3 = makeOffer(transferId: Data(repeating: 3, count: 16), batchId: Data(repeating: 10, count: 8), fileSize: 4)
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 12, offer: o3), now: 120)
        _ = receiver.resolvePrompt(.accept, streamId: 12, now: 121)
        sink.failWrite = true
        _ = receiver.handle(FileTransferCodec.dataMessage(streamId: 12, chunk: Data("12".utf8))!, now: 122)
        XCTAssertEqual(receiver.lastResultCode, FileTransferErrorCode.ioError)
        sink.failWrite = false

        let o4 = makeOffer(transferId: Data(repeating: 4, count: 16), batchId: Data(repeating: 11, count: 8), fileSize: 4)
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 13, offer: o4), now: 130)
        _ = receiver.resolvePrompt(.accept, streamId: 13, now: 131)
        _ = receiver.handle(
            ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.finish, streamId: 13, body: FileFinish(totalSize: 4, sha256: Data(repeating: 0, count: 32)).encode()!),
            now: 132
        )
        XCTAssertEqual(receiver.lastResultCode, FileTransferErrorCode.sizeMismatch)

        let o5 = makeOffer(transferId: Data(repeating: 5, count: 16), batchId: Data(repeating: 12, count: 8), fileSize: 2)
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 14, offer: o5), now: 140)
        _ = receiver.resolvePrompt(.accept, streamId: 14, now: 141)
        let two = Data("ok".utf8)
        _ = receiver.handle(FileTransferCodec.dataMessage(streamId: 14, chunk: two)!, now: 142)
        sink.failPublish = true
        _ = receiver.handle(
            ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.finish, streamId: 14, body: FileFinish(totalSize: 2, sha256: Data(SHA256.hash(data: two))).encode()!),
            now: 143
        )
        XCTAssertEqual(receiver.lastResultCode, FileTransferErrorCode.ioError)
        sink.failPublish = false

        let o6 = makeOffer(transferId: Data(repeating: 6, count: 16), batchId: Data(repeating: 13, count: 8), fileSize: 4)
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 15, offer: o6), now: 150)
        _ = receiver.resolvePrompt(.accept, streamId: 15, now: 151)
        _ = receiver.handle(FileTransferCodec.dataMessage(streamId: 15, chunk: Data("ab".utf8))!, now: 152)
        sink.failTruncate = true
        _ = receiver.handle(ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.start, streamId: 15, body: FileStart(offset: 0).encode()), now: 153)
        XCTAssertEqual(receiver.lastResultCode, FileTransferErrorCode.ioError)
        sink.failTruncate = false

        let o7 = makeOffer(transferId: Data(repeating: 7, count: 16), batchId: Data(repeating: 14, count: 8), fileSize: 4)
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 16, offer: o7), now: 160)
        _ = receiver.resolvePrompt(.accept, streamId: 16, now: 161)
        receiver.sessionDidClose(keepPartial: false)
        XCTAssertNil(receiver.active)

        let o8 = makeOffer(transferId: Data(repeating: 8, count: 16), batchId: Data(repeating: 15, count: 8), fileSize: 4)
        _ = receiver.handle(FileTransferCodec.offerMessage(streamId: 17, offer: o8), now: 170)
        _ = receiver.resolvePrompt(.accept, streamId: 17, now: 171)
        receiver.forgetDevice()
        XCTAssertNil(receiver.active)
    }

    // MARK: - FileTransferSender edge cases

    func test_sender_resumePrefixHashResultTimeoutCancelAndReadError() {
        let payload = Data("abcdefghij".utf8)
        let src = MemoryFileSource(payload: payload)
        XCTAssertEqual(FileTransferSender.FileSourceBox(src), FileTransferSender.FileSourceBox(src))

        let sender = FileTransferSender(
            files: [.init(source: src, name: "test.bin", mime: "application/octet-stream")],
            hasherFactory: FakeHasherFactory()
        )
        XCTAssertTrue(sender.cancel().isEmpty)

        _ = sender.startNext(streamId: 1, now: 100)
        XCTAssertTrue(sender.handle(
            ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: 0xEE, streamId: 1, body: Data()),
            now: 110
        ).isEmpty)

        let timeoutOut = sender.tick(now: 100 + FileTransferLimits.promptTimeoutMs, videoUnhealthy: false)
        XCTAssertEqual(sender.state, .cancelled)
        XCTAssertEqual(timeoutOut, [.reset(streamId: 1, code: ControlErrorCode.cancelledByUser)])

        let sender2 = FileTransferSender(
            files: [.init(source: src, name: "test.bin", mime: "application/octet-stream")],
            hasherFactory: FakeHasherFactory()
        )
        _ = sender2.startNext(streamId: 2, now: 200)
        let prefixHash = Data(SHA256.hash(data: payload.prefix(4)))
        let acceptMatch = FileAccept(transferId: sender2.transferId!, resumeOffset: 4, prefixHash: prefixHash)
        let startOut = sender2.handle(
            ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.accept, streamId: 2, body: acceptMatch.encode()!),
            now: 210
        )
        XCTAssertEqual(startOut, [.start(FileStart(offset: 4), streamId: 2)])
        XCTAssertEqual(sender2.bytesSent, 4)

        sender2.onCredit(bytes: 1024)
        _ = sender2.tick(now: 211, videoUnhealthy: true)
        _ = sender2.tick(now: 212, videoUnhealthy: true)

        _ = sender2.handle(
            ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.result, streamId: 2, body: FileResult(code: FileTransferErrorCode.hashMismatch).encode()),
            now: 220
        )
        XCTAssertEqual(sender2.state, .failed(FileTransferErrorCode.hashMismatch))

        let sender3 = FileTransferSender(
            files: [.init(source: src, name: "test.bin", mime: "application/octet-stream")],
            hasherFactory: FakeHasherFactory()
        )
        _ = sender3.startNext(streamId: 3, now: 300)
        let acceptMismatch = FileAccept(transferId: sender3.transferId!, resumeOffset: 4, prefixHash: Data(repeating: 0, count: 32))
        let startZero = sender3.handle(
            ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.accept, streamId: 3, body: acceptMismatch.encode()!),
            now: 310
        )
        XCTAssertEqual(startZero, [.start(FileStart(offset: 0), streamId: 3)])

        let cancelOut = sender3.cancel()
        XCTAssertEqual(cancelOut, [.reset(streamId: 3, code: ControlErrorCode.cancelledByUser)])
        XCTAssertEqual(sender3.state, .cancelled)

        let failSrc = MemoryFileSource(payload: payload)
        failSrc.failRead = true
        let sender4 = FileTransferSender(
            files: [.init(source: failSrc, name: "test.bin", mime: "application/octet-stream")],
            hasherFactory: FakeHasherFactory()
        )
        _ = sender4.startNext(streamId: 4, now: 400)
        let acceptErr = FileAccept(transferId: sender4.transferId!, resumeOffset: 4, prefixHash: prefixHash)
        let startErr = sender4.handle(
            ControlMessage(capabilityId: ControlCapabilityId.fileTransfer, messageType: FileTransferMessageType.accept, streamId: 4, body: acceptErr.encode()!),
            now: 410
        )
        XCTAssertEqual(startErr, [.start(FileStart(offset: 0), streamId: 4)])
    }

    // MARK: - TransferListPresenter & FileDropTargetsPresenter

    func test_transferListPresenter_allStatesSpeedsAndErrors() {
        func snap(_ state: TransferState, dir: ControlPolicyDirection = .inbound) -> TransferSnapshot {
            TransferSnapshot(
                transferId: Data(repeating: 1, count: 16),
                streamId: 1,
                sanitizedName: "file.txt",
                fileSize: 100,
                bytesTransferred: 50,
                state: state,
                direction: dir,
                batchIndex: 0,
                batchCount: 1
            )
        }

        let states: [TransferState] = [
            .awaitingConsent,
            .transferring,
            .verifying,
            .completed,
            .declined,
            .cancelled,
            .interrupted,
            .offered,
            .failed(FileTransferErrorCode.noSpace),
            .failed(FileTransferErrorCode.fileTooLarge),
            .failed(FileTransferErrorCode.hashMismatch),
            .failed(FileTransferErrorCode.sizeMismatch),
            .failed(FileTransferErrorCode.sourceUnavailable),
            .failed(999)
        ]

        let rowsZero = TransferListPresenter.rows(from: states.map { snap($0) }, speedBytesPerSec: 0)
        XCTAssertEqual(rowsZero[0].subtitle, "Waiting…")
        XCTAssertEqual(rowsZero[1].subtitle, "Transferring…")
        XCTAssertEqual(rowsZero[2].subtitle, "Verifying…")
        XCTAssertEqual(rowsZero[3].subtitle, "Done")
        XCTAssertTrue(rowsZero[3].canReveal)
        XCTAssertFalse(rowsZero[3].canCancel)
        XCTAssertEqual(rowsZero[4].subtitle, "Declined")
        XCTAssertEqual(rowsZero[5].subtitle, "Cancelled")
        XCTAssertEqual(rowsZero[6].subtitle, "Interrupted")
        XCTAssertEqual(rowsZero[7].subtitle, "Offered")
        XCTAssertEqual(rowsZero[8].subtitle, "Out of space")
        XCTAssertEqual(rowsZero[9].subtitle, "File too large")
        XCTAssertEqual(rowsZero[10].subtitle, "Failed — send again")
        XCTAssertEqual(rowsZero[11].subtitle, "Failed — send again")
        XCTAssertEqual(rowsZero[12].subtitle, "File changed while sending")
        XCTAssertEqual(rowsZero[13].subtitle, "Failed")

        XCTAssertEqual(TransferListPresenter.rows(from: [snap(.transferring)], speedBytesPerSec: 500)[0].subtitle, "500 B/s")
        XCTAssertEqual(TransferListPresenter.rows(from: [snap(.transferring)], speedBytesPerSec: 25_000)[0].subtitle, "25 KB/s")
        XCTAssertEqual(TransferListPresenter.rows(from: [snap(.transferring)], speedBytesPerSec: 2_500_000)[0].subtitle, "2.5 MB/s")
        XCTAssertFalse(TransferListPresenter.rows(from: [snap(.completed, dir: .outbound)])[0].canReveal)
    }

    func test_fileDropTargetsPresenter_allBranches() {
        let rows = FileDropTargetsPresenter.rows(devices: [
            .init(id: Data([1]), name: "Old Phone", hasCapability: false, filesEnabled: true),
            .init(id: Data([2]), name: "Muted Phone", hasCapability: true, filesEnabled: false),
            .init(id: Data([3]), name: "Phone A", hasCapability: true, filesEnabled: true),
            .init(id: Data([4]), name: "Phone B", hasCapability: true, filesEnabled: true)
        ])
        XCTAssertEqual(rows.count, 5)
        XCTAssertEqual(rows[0].title, "All devices")
        XCTAssertEqual(rows[1].detail, "Update Duetoo on Old Phone to send files")
        XCTAssertEqual(rows[2].detail, "Files Off")
        XCTAssertEqual(rows[3].detail, "Drop files here")
    }
}
