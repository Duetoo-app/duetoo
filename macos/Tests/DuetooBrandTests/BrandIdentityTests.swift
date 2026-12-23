import XCTest
#if canImport(Foundation)
import Foundation
#endif

/// Brand / packaging identity checks that run on Linux (no AppKit).
final class BrandIdentityTests: XCTestCase {
    private var repoRoot: URL {
        // Tests/DuetooBrandTests -> Tests -> macos -> repo root
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private var macosRoot: URL {
        repoRoot.appendingPathComponent("macos")
    }

    func testInfoPlistUsesDuetooIdentityAndBonjour() throws {
        let plistURL = macosRoot.appendingPathComponent("Info.plist")
        let data = try Data(contentsOf: plistURL)
        let plist = try PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ) as? [String: Any]
        XCTAssertEqual(plist?["CFBundleName"] as? String, "Duetoo")
        XCTAssertEqual(plist?["CFBundleExecutable"] as? String, "Duetoo")
        XCTAssertEqual(plist?["CFBundleIdentifier"] as? String, "com.dutoo.dutoo")
        XCTAssertEqual(plist?["CFBundleIconFile"] as? String, "AppIcon")
        let bonjour = plist?["NSBonjourServices"] as? [String]
        XCTAssertEqual(bonjour, ["_duetoo._tcp"])
        XCTAssertFalse(
            (bonjour ?? []).contains("_tabletdisplay._tcp"),
            "source Info.plist must not advertise _tabletdisplay._tcp"
        )
    }

    func testPackageManifestRenamedToDuetoo() throws {
        let text = try String(
            contentsOf: macosRoot.appendingPathComponent("Package.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(text.contains("name: \"Duetoo\""))
        XCTAssertTrue(text.contains(".executable(name: \"Duetoo\""))
        XCTAssertTrue(text.contains("path: \"Sources/Duetoo\""))
        XCTAssertFalse(text.contains("TabletDisplay"))
    }

    func testDeadDiscoveryServiceRemoved() {
        let dead = macosRoot
            .appendingPathComponent("Sources/Duetoo/DiscoveryService.swift")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: dead.path),
            "DiscoveryService.swift should be removed; NetworkServer advertises _duetoo._tcp"
        )
    }

    func testNetworkServerAdvertisesDiscoveryTxt() throws {
        let text = try String(
            contentsOf: macosRoot.appendingPathComponent("Sources/Duetoo/NetworkServer.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            text.contains("makeBonjourService"),
            "NetworkServer must build Bonjour service via makeBonjourService"
        )
        XCTAssertTrue(
            text.contains("DiscoveryTxt"),
            "Bonjour advertise must use Spec 017 DiscoveryTxt"
        )
        XCTAssertFalse(
            text.contains("NWListener.Service(name: \"Duetoo\", type: \"_duetoo._tcp\")"),
            "Fixed-name Bonjour advertise without TXT must be gone"
        )
    }

    func testMenuBarTemplateAndAppIconPresent() {
        let resources = macosRoot.appendingPathComponent("Resources")
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: resources.appendingPathComponent("MenuBarMarkTemplate.png").path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: resources.appendingPathComponent("MenuBarMarkTemplate@2x.png").path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: resources.appendingPathComponent("AppIcon.iconset").path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: resources.appendingPathComponent("AppIcon.icns").path
            )
        )
        let spmResources = macosRoot.appendingPathComponent("Sources/Duetoo/Resources")
        for name in ["BrandLockup.png", "BrandLockup@2x.png", "BrandMark.png", "BrandMark@2x.png"] {
            XCTAssertTrue(
                FileManager.default.fileExists(
                    atPath: resources.appendingPathComponent(name).path
                ),
                "missing \(name) in macos/Resources"
            )
            XCTAssertTrue(
                FileManager.default.fileExists(
                    atPath: spmResources.appendingPathComponent(name).path
                ),
                "missing \(name) in macos/Sources/Duetoo/Resources"
            )
        }
    }

    func testControlCenterSidebarUsesDerivedLockupAsset() throws {
        let sidebar = try String(
            contentsOf: macosRoot.appendingPathComponent(
                "Sources/Duetoo/ControlCenter/Components/ControlCenterSidebar.swift"
            ),
            encoding: .utf8
        )
        XCTAssertTrue(
            sidebar.contains("BrandAssets.loadLockup()"),
            "ControlCenterSidebar must display the derived BrandLockup asset"
        )
        XCTAssertFalse(
            sidebar.contains("Text(\"duetoo\")"),
            "ControlCenterSidebar must not replace the original SVG wordmark with plain Text"
        )
    }

    func testBuildMacAppScriptCopiesIconAndUsesPlist() throws {
        let script = try String(
            contentsOf: repoRoot.appendingPathComponent("scripts/build-mac-app.sh"),
            encoding: .utf8
        )
        let packaging = try String(
            contentsOf: repoRoot.appendingPathComponent(
                "scripts/lib/package-mac-app.sh"
            ),
            encoding: .utf8
        )
        XCTAssertTrue(script.contains("package-mac-app.sh"))
        XCTAssertTrue(script.contains("package_duetoo_app"))
        XCTAssertTrue(packaging.contains("AppIcon.icns"))
        XCTAssertTrue(
            packaging.contains("CFBundleIconFile") || packaging.contains("Info.plist")
        )
        XCTAssertTrue(packaging.contains("Duetoo_Duetoo.bundle"))
        XCTAssertTrue(packaging.contains("cp") && packaging.contains("Duetoo"))
        XCTAssertFalse(packaging.contains("cp TabletDisplay "))
    }
}
