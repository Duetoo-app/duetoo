import XCTest
@testable import DuetooCore

final class ClipboardHubTests: XCTestCase {
    private let pasteboard = FakePasteboard()
    private let consent = InMemoryClipboardConsentStore()
    private var ids = [Data(repeating: 1, count: 16), Data(repeating: 2, count: 16)]

    private func makeHub(relay: Bool = true) -> ClipboardHub {
        ClipboardHub(
            pasteboard: pasteboard,
            consent: consent,
            timing: ClipboardTiming(debounceMs: 0, maxWaitMs: 0, minSendIntervalMs: 0),
            relayEnabled: relay
        )
    }

    private func record(_ id: Data, createdAt: UInt64 = 1) -> TrustRecord {
        TrustRecord(
            deviceId: id,
            devicePub: Data(count: 65),
            name: "D",
            permission: .control,
            createdAt: createdAt
        )
    }

    func test_fanOutHonorsPerDeviceMode() {
        let hub = makeHub()
        consent.setMode(.macToDevice, for: ids[0], epoch: TrustEpoch(rawValue: 1))
        consent.setMode(.off, for: ids[1], epoch: TrustEpoch(rawValue: 1))
        _ = hub.attach(
            deviceId: ids[0],
            record: record(ids[0]),
            permission: .control,
            peerMaxTextBytes: 32_000,
            clipIdGenerator: { 1 }
        )
        _ = hub.attach(
            deviceId: ids[1],
            record: record(ids[1]),
            permission: .control,
            peerMaxTextBytes: 32_000,
            clipIdGenerator: { 2 }
        )
        _ = hub.peerState([.accepting], deviceId: ids[0])
        _ = hub.peerState([.accepting], deviceId: ids[1])

        // Baseline
        pasteboard.simulateExternalCopy(Data("base".utf8))
        _ = hub.poll(now: 0)
        pasteboard.simulateExternalCopy(Data("hello".utf8))
        let events = hub.poll(now: 10)
        let sends = events.compactMap { event -> Data? in
            if case .command(let id, .sendText) = event { return id }
            return nil
        }
        XCTAssertEqual(sends, [ids[0]])
    }

    func test_relayExcludesOrigin() {
        let hub = makeHub(relay: true)
        for id in ids {
            consent.setMode(.both, for: id, epoch: TrustEpoch(rawValue: 1))
            _ = hub.attach(
                deviceId: id,
                record: record(id),
                permission: .control,
                peerMaxTextBytes: 32_000
            )
            _ = hub.peerState([.sending, .accepting], deviceId: id)
        }
        let events = hub.remoteText(
            deviceId: ids[0],
            clipId: 99,
            flags: 0,
            text: Data("relay".utf8),
            streamId: 0,
            now: 0
        )
        let relayed = events.compactMap { event -> (Data, UInt64)? in
            if case .command(let id, .sendText(let clipId, _, _)) = event {
                return (id, clipId)
            }
            return nil
        }
        XCTAssertEqual(relayed.count, 1)
        XCTAssertEqual(relayed.first?.0, ids[1])
        XCTAssertEqual(relayed.first?.1, 99)
    }

    func test_globalPauseAndForget() {
        let hub = makeHub()
        consent.setMode(.macToDevice, for: ids[0], epoch: TrustEpoch(rawValue: 1))
        _ = hub.attach(
            deviceId: ids[0],
            record: record(ids[0]),
            permission: .control,
            peerMaxTextBytes: 32_000
        )
        _ = hub.peerState([.accepting], deviceId: ids[0])
        XCTAssertFalse(hub.setPaused(true).isEmpty)
        pasteboard.simulateExternalCopy(Data("x".utf8))
        XCTAssertEqual(hub.poll(now: 0), [])
        hub.forget(deviceId: ids[0])
        XCTAssertNil(hub.devices[ids[0]])
        XCTAssertEqual(
            consent.mode(for: ids[0], record: record(ids[0])),
            .off
        )
    }

    func test_sessionCloseDropsPending() {
        let hub = makeHub()
        consent.setMode(.macToDevice, for: ids[0], epoch: TrustEpoch(rawValue: 1))
        _ = hub.attach(
            deviceId: ids[0],
            record: record(ids[0]),
            permission: .control,
            peerMaxTextBytes: 32_000
        )
        hub.detach(deviceId: ids[0])
        XCTAssertTrue(hub.devices.isEmpty)
    }
}
