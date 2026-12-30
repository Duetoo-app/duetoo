import XCTest
import CryptoKit
import DuetooCore

final class FileTransferResumeTests: XCTestCase {
    func test_resumeAcceptsMatchingJournalWithoutPrompt() {
        let sink = MemoryFileSink()
        sink.bytes = Data("hello".utf8)
        sink.durableOffset = 5
        let journal = InMemoryJournalStore()
        let transferId = Data(repeating: 1, count: 16)
        let batchId = Data(repeating: 2, count: 8)
        let deviceId = Data([9])
        journal.upsert(
            FileTransferJournalEntry(
                deviceId: deviceId,
                transferId: transferId,
                batchId: batchId,
                batchIndex: 0,
                batchCount: 1,
                batchTotalSize: 10,
                sanitizedName: "a.bin",
                fileSize: 10,
                bytesDurable: 5,
                createdAtMs: 0
            )
        )
        let prompter = RecordingPrompter()
        let receiver = FileTransferReceiver(
            deviceId: deviceId,
            peerParams: .defaults,
            resumeNegotiated: true,
            sink: sink,
            hasherFactory: FakeHasherFactory(),
            freeSpace: FixedFreeSpace(UInt64.max),
            prompter: prompter,
            journal: journal
        )
        var offer = FileOffer(
            transferId: transferId,
            batchId: batchId,
            batchIndex: 0,
            batchCount: 1,
            batchTotalSize: 10,
            fileSize: 10,
            modifiedMillis: 0,
            hashAlgo: 1,
            flags: FileOffer.resumeFlag,
            name: "a.bin",
            mime: ""
        )
        let out = receiver.handle(
            FileTransferCodec.offerMessage(streamId: 2, offer: offer),
            now: 1
        )
        XCTAssertNil(prompter.lastRespond)
        XCTAssertTrue(out.contains {
            if case .accept(let accept, 2) = $0 {
                return accept.resumeOffset == 5
            }
            return false
        })
        _ = offer
    }

    func test_forgetDeletesJournal() {
        let journal = InMemoryJournalStore()
        let deviceId = Data([1])
        journal.upsert(
            FileTransferJournalEntry(
                deviceId: deviceId,
                transferId: Data(repeating: 1, count: 16),
                batchId: Data(repeating: 2, count: 8),
                batchIndex: 0,
                batchCount: 1,
                batchTotalSize: 1,
                sanitizedName: "a",
                fileSize: 1,
                bytesDurable: 0,
                createdAtMs: 0
            )
        )
        let receiver = FileTransferReceiver(
            deviceId: deviceId,
            peerParams: .defaults,
            resumeNegotiated: true,
            sink: MemoryFileSink(),
            hasherFactory: FakeHasherFactory(),
            freeSpace: FixedFreeSpace(UInt64.max),
            prompter: RecordingPrompter(),
            journal: journal
        )
        receiver.forgetDevice()
        XCTAssertTrue(journal.loadAll().isEmpty)
    }
}

final class FileTransferHandlerTests: XCTestCase {
    func test_registersCapabilityAndUnsupportedType() {
        let settings = FileTransferSettings(store: InMemoryFileTransferSettingsStore())
        let handler = FileTransferHandler(
            settings: settings,
            sinkFactory: { MemoryFileSink() },
            hasherFactory: FakeHasherFactory(),
            freeSpace: FixedFreeSpace(UInt64.max),
            prompter: RecordingPrompter(),
            journal: InMemoryJournalStore()
        )
        XCTAssertEqual(handler.descriptor.id, ControlCapabilityId.fileTransfer)
        XCTAssertEqual(handler.descriptor.priority, .bulk)
        let registry = ControlPolicyRegistry()
        FileTransferPolicy.register(in: registry, settings: settings)
        let dispatcher = ControlDispatcher(
            side: .host,
            deviceId: Data([1]),
            permission: .control,
            registry: registry,
            handlers: [handler],
            clock: { 0 }
        )
        dispatcher.start()
        // Peer CAPS with FILE_TRANSFER
        let peerCaps = CapsMessage(entries: [
            .core(),
            CapabilityEntry(
                id: ControlCapabilityId.fileTransfer,
                maxRevision: 1,
                roles: [.send, .receive],
                params: FileTransferParams.defaults.encode()
            )
        ])
        // Drive negotiation via channel by exchanging CAPS through dispatcher receive
        // after start — host sends CAPS first; feed peer CAPS plaintext.
        guard let capsBody = peerCaps.encode() else {
            return XCTFail("caps")
        }
        let capsMessage = ControlMessage(
            flags: [.mustUnderstand],
            capabilityId: ControlCapabilityId.core,
            messageType: CoreMessageType.caps,
            streamId: 0,
            body: capsBody
        )
        dispatcher.receive(capsMessage.encode())
        XCTAssertNotNil(handler.negotiated)
        let unsupported = handler.handle(
            ControlMessage(
                capabilityId: ControlCapabilityId.fileTransfer,
                messageType: 0x00FF,
                streamId: 2,
                body: Data()
            ),
            context: dispatcher
        )
        XCTAssertEqual(unsupported, .unsupportedType)
    }
}
