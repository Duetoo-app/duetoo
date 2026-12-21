import XCTest
@testable import DuetooCore

final class MirrorEncodePolicyTests: XCTestCase {
    override func tearDown() {
        MirrorEncodePolicy.perSessionEncode = true
        super.tearDown()
    }

    func test_perSessionEncodeEnabled() {
        XCTAssertTrue(MirrorEncodePolicy.perSessionEncode)
    }

    func test_mirrorSourceIdIsPerDevice() {
        let id = Data([0xAB, 0xCD])
        let source = MirrorEncodePolicy.sourceId(for: id, mode: .mirror)
        XCTAssertEqual(source, DisplaySourceID.mirror(deviceId: id))
        XCTAssertTrue(source.isMirrorSource)
        XCTAssertFalse(source.isPrimaryMirror)
    }

    func test_legacyCoveringUsesPrimaryMirrorWhenDisabled() {
        MirrorEncodePolicy.perSessionEncode = false
        let id = Data([0x01])
        XCTAssertEqual(
            MirrorEncodePolicy.sourceId(for: id, mode: .mirror),
            .primaryMirror
        )
    }

    func test_extendSourceIdUnchanged() {
        let id = Data([0x01])
        let source = MirrorEncodePolicy.sourceId(for: id, mode: .extend)
        XCTAssertEqual(source, DisplaySourceID.extend(deviceId: id))
    }
}

final class HostHevcSupportTests: XCTestCase {
    override func tearDown() {
        HostHevcSupport.override = nil
        QualityPreset.runtimeOverride = nil
        super.tearDown()
    }

    func test_overrideForcesAvailability() {
        HostHevcSupport.override = true
        XCTAssertTrue(HostHevcSupport.isAvailable)
        HostHevcSupport.override = false
        XCTAssertFalse(HostHevcSupport.isAvailable)
    }

    func test_qualityPresetCurrentUsesOverride() {
        QualityPreset.runtimeOverride = .sharp
        XCTAssertEqual(QualityPreset.current(), .sharp)
        QualityPreset.runtimeOverride = nil
        XCTAssertEqual(QualityPreset.current(), QualityPreset.load())
    }
}
