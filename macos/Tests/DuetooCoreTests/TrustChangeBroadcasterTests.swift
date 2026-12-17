import XCTest
@testable import DuetooCore

final class TrustChangeBroadcasterTests: XCTestCase {
    private let device = Data(repeating: 0x11, count: 16)

    func test_notifyCallsObserversSynchronouslyInRegistrationOrder() {
        let broadcaster = TrustChangeBroadcaster()
        var calls: [String] = []
        let first = RecordingObserver { calls.append("first:\($0.deviceId.count)") }
        let second = RecordingObserver { _ in calls.append("second") }
        broadcaster.register(first, name: "first")
        broadcaster.register(second, name: "second")

        broadcaster.notify(.forgotten(deviceId: device))

        XCTAssertEqual(calls, ["first:16", "second"])
        XCTAssertEqual(first.received, [.forgotten(deviceId: device)])
        XCTAssertEqual(second.received, [.forgotten(deviceId: device)])
    }

    func test_notifyWithNoObserversIsANoOp() {
        let broadcaster = TrustChangeBroadcaster()
        broadcaster.notify(.forgotten(deviceId: device))
        XCTAssertEqual(broadcaster.registeredNames, [])
    }

    func test_registeringSameObserverTwiceDoesNotDuplicateDelivery() {
        let broadcaster = TrustChangeBroadcaster()
        let observer = RecordingObserver()
        broadcaster.register(observer, name: "a")
        broadcaster.register(observer, name: "renamed")

        broadcaster.notify(.autoConnectChanged(deviceId: device, enabled: false))

        XCTAssertEqual(observer.received.count, 1)
        XCTAssertEqual(broadcaster.registeredNames, ["renamed"])
    }

    func test_unregisterStopsDelivery() {
        let broadcaster = TrustChangeBroadcaster()
        let kept = RecordingObserver()
        let removed = RecordingObserver()
        broadcaster.register(removed, name: "removed")
        broadcaster.register(kept, name: "kept")
        broadcaster.unregister(removed)

        broadcaster.notify(.forgotten(deviceId: device))

        XCTAssertTrue(removed.received.isEmpty)
        XCTAssertEqual(kept.received.count, 1)
        XCTAssertEqual(broadcaster.registeredNames, ["kept"])
    }

    func test_unregisterOfUnknownObserverIsIgnored() {
        let broadcaster = TrustChangeBroadcaster()
        broadcaster.unregister(RecordingObserver())
        XCTAssertEqual(broadcaster.registeredNames, [])
    }

    func test_deallocatedObserversAreSkippedAndPruned() {
        let broadcaster = TrustChangeBroadcaster()
        let survivor = RecordingObserver()
        broadcaster.register(survivor, name: "survivor")
        autoreleasepool {
            let transient = RecordingObserver()
            broadcaster.register(transient, name: "transient")
            XCTAssertEqual(broadcaster.registeredNames, ["survivor", "transient"])
        }

        broadcaster.notify(.forgotten(deviceId: device))

        XCTAssertEqual(survivor.received.count, 1)
        XCTAssertEqual(broadcaster.registeredNames, ["survivor"])
    }

    func test_registrationDuringNotifyTakesEffectOnNextChange() {
        let broadcaster = TrustChangeBroadcaster()
        let late = RecordingObserver()
        let registrar = RecordingObserver { _ in
            broadcaster.register(late, name: "late")
        }
        broadcaster.register(registrar, name: "registrar")

        broadcaster.notify(.forgotten(deviceId: device))
        XCTAssertTrue(late.received.isEmpty)

        broadcaster.notify(.forgotten(deviceId: device))
        XCTAssertEqual(late.received.count, 1)
    }

    func test_reentrantNotifyFromObserverDoesNotDeadlock() {
        let broadcaster = TrustChangeBroadcaster()
        let downstream = RecordingObserver()
        var raisedFollowUp = false
        let reentrant = RecordingObserver { change in
            guard !raisedFollowUp else { return }
            raisedFollowUp = true
            broadcaster.notify(.autoConnectChanged(
                deviceId: change.deviceId,
                enabled: false
            ))
        }
        broadcaster.register(reentrant, name: "reentrant")
        broadcaster.register(downstream, name: "downstream")

        broadcaster.notify(.forgotten(deviceId: device))

        XCTAssertEqual(downstream.received, [
            .autoConnectChanged(deviceId: device, enabled: false),
            .forgotten(deviceId: device)
        ])
    }

    func test_slowObserverIsReportedButLaterObserversStillRun() {
        var nowNanos: UInt64 = 0
        var slow: [(String, UInt64)] = []
        let broadcaster = TrustChangeBroadcaster(
            clock: { nowNanos },
            slowObserverThresholdNanos: 50_000_000,
            onSlowObserver: { name, _, elapsed in slow.append((name, elapsed)) }
        )
        let blocker = RecordingObserver { _ in nowNanos += 80_000_000 }
        let fast = RecordingObserver { _ in nowNanos += 1_000_000 }
        let later = RecordingObserver()
        broadcaster.register(blocker, name: "blocker")
        broadcaster.register(fast, name: "fast")
        broadcaster.register(later, name: "later")

        broadcaster.notify(.forgotten(deviceId: device))

        XCTAssertEqual(slow.count, 1)
        XCTAssertEqual(slow.first?.0, "blocker")
        XCTAssertEqual(slow.first?.1, 80_000_000)
        XCTAssertEqual(later.received.count, 1)
    }

    func test_observerExactlyAtThresholdIsNotSlow() {
        var nowNanos: UInt64 = 0
        var slowCount = 0
        let broadcaster = TrustChangeBroadcaster(
            clock: { nowNanos },
            slowObserverThresholdNanos: 10,
            onSlowObserver: { _, _, _ in slowCount += 1 }
        )
        let observer = RecordingObserver { _ in nowNanos += 10 }
        broadcaster.register(observer, name: "edge")

        broadcaster.notify(.forgotten(deviceId: device))

        XCTAssertEqual(slowCount, 0)
    }

    func test_trustChangeExposesItsDeviceId() {
        XCTAssertEqual(TrustChange.forgotten(deviceId: device).deviceId, device)
        XCTAssertEqual(
            TrustChange.permissionChanged(
                deviceId: device,
                from: .viewOnly,
                to: .control
            ).deviceId,
            device
        )
        XCTAssertEqual(
            TrustChange.autoConnectChanged(deviceId: device, enabled: true).deviceId,
            device
        )
    }
}

final class RecordingObserver: TrustChangeObserver {
    private(set) var received: [TrustChange] = []
    private let onChange: (TrustChange) -> Void

    init(onChange: @escaping (TrustChange) -> Void = { _ in }) {
        self.onChange = onChange
    }

    func trustDidChange(_ change: TrustChange) {
        received.append(change)
        onChange(change)
    }
}
