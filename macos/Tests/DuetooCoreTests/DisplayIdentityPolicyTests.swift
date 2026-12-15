import XCTest
@testable import DuetooCore

final class DisplayIdentityPolicyTests: XCTestCase {
    private func snap(
        id: UInt32,
        main: Bool,
        builtin: Bool,
        vendor: UInt32,
        product: UInt32,
        x: Int,
        w: Int,
        h: Int = 1080,
        serial: UInt32 = 1
    ) -> DisplayIdentityPolicy.Snapshot {
        .init(
            id: id,
            isMain: main,
            isBuiltin: builtin,
            vendorID: vendor,
            productID: product,
            serial: serial,
            originX: x,
            originY: 0,
            widthPoints: w,
            heightPoints: h
        )
    }

    func test_role_duetooByVendorProduct() {
        XCTAssertEqual(
            DisplayIdentityPolicy.role(
                isBuiltin: false,
                vendorID: 0x544F,
                productID: 0x4455
            ),
            .duetooVirtual
        )
        XCTAssertEqual(
            DisplayIdentityPolicy.role(
                isBuiltin: true,
                vendorID: 0x0610,
                productID: 0xA059
            ),
            .builtin
        )
        XCTAssertEqual(
            DisplayIdentityPolicy.role(
                isBuiltin: false,
                vendorID: 0x410C,
                productID: 0xC330
            ),
            .external
        )
    }

    func test_physicalDesktopMaxX_includesBuiltinAndHDMI() {
        // HDMI main at 0, built-in to the right — real Mostafa desk shape.
        let snaps = [
            snap(id: 3, main: true, builtin: false, vendor: 0x410C, product: 0xC330, x: 0, w: 1920),
            snap(id: 1, main: false, builtin: true, vendor: 0x0610, product: 0xA059, x: 3148, w: 1512, h: 982),
            snap(id: 6, main: false, builtin: false, vendor: 0x544F, product: 0x4455, x: 1920, w: 1228, h: 800),
        ]
        XCTAssertEqual(DisplayIdentityPolicy.physicalDesktopMaxX(snaps), 3148 + 1512)
        XCTAssertEqual(DisplayIdentityPolicy.duetooVirtualDisplays(snaps).map(\.id), [6])
        XCTAssertEqual(DisplayIdentityPolicy.mirrorCaptureDisplayID(snaps), 3)
        XCTAssertEqual(DisplayIdentityPolicy.builtinDisplay(snaps)?.id, 1)
    }

    func test_mirrorCapturePrefersMainEvenWhenHDMI() {
        let snaps = [
            snap(id: 3, main: true, builtin: false, vendor: 0x410C, product: 0xC330, x: 0, w: 1920),
            snap(id: 1, main: false, builtin: true, vendor: 0x0610, product: 0xA059, x: 1920, w: 1512),
        ]
        XCTAssertEqual(DisplayIdentityPolicy.mirrorCaptureDisplayID(snaps), 3)
    }

    /// Online mirror members can report isMain; never capture a Duetoo virtual.
    func test_mainDisplay_excludesDuetooVirtualEvenIfMarkedMain() {
        let snaps = [
            snap(
                id: 41, main: true, builtin: false,
                vendor: 0x544F, product: 0x4455, x: 0, w: 1920
            ),
            snap(
                id: 3, main: true, builtin: false,
                vendor: 0x410C, product: 0xC330, x: 0, w: 1920
            ),
            snap(
                id: 1, main: false, builtin: true,
                vendor: 0x0610, product: 0xA059, x: 1920, w: 1512
            ),
        ]
        XCTAssertEqual(DisplayIdentityPolicy.mainDisplay(snaps)?.id, 3)
        XCTAssertEqual(DisplayIdentityPolicy.mirrorCaptureDisplayID(snaps), 3)
        XCTAssertNotEqual(
            DisplayIdentityPolicy.mirrorCaptureDisplayID(snaps),
            41
        )
    }

    func test_physicalPins_matchByVendorProductSerialNotIndex() {
        let snaps = [
            snap(
                id: 3, main: true, builtin: false,
                vendor: 0x410C, product: 0xC330, x: 0, w: 1920, serial: 3066
            ),
            snap(
                id: 1, main: false, builtin: true,
                vendor: 0x0610, product: 0xA059, x: 1920, w: 1512,
                serial: 4_251_086_178
            ),
        ]
        let pins = DisplayIdentityPolicy.physicalPins(from: snaps)
        XCTAssertEqual(pins.count, 2)
        // After scramble CG ids can reshuffle — match identity, not index.
        let builtinPin = pins.first { $0.isBuiltin }!
        let found = DisplayIdentityPolicy.match(
            pin: builtinPin,
            in: [
                snap(
                    id: 99, main: true, builtin: true,
                    vendor: 0x0610, product: 0xA059, x: 0, w: 1512,
                    serial: 4_251_086_178
                ),
                snap(
                    id: 3, main: false, builtin: false,
                    vendor: 0x410C, product: 0xC330, x: 1512, w: 1920,
                    serial: 3066
                ),
            ]
        )
        XCTAssertEqual(found?.id, 99)
        XCTAssertEqual(found?.originX, 0)
    }
}
