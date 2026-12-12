import XCTest
#if canImport(Foundation)
import Foundation
#endif

/// Ensures pairing countdown timers are wired for RunLoop.Mode.common so the
/// menu-bar title keeps ticking while NSMenu event tracking is active.
final class CommonModeTimerWiringTests: XCTestCase {
    private var duetooSources: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Duetoo")
    }

    func test_appDelegateUsesCommonModeTimerForMenuRefresh() throws {
        let text = try String(
            contentsOf: duetooSources.appendingPathComponent("AppDelegate.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            text.contains("CommonModeTimer.scheduleRepeating"),
            "AppDelegate menu refresh must use CommonModeTimer (RunLoop .common)"
        )
        XCTAssertFalse(
            text.contains("menuRefreshTimer = Timer.scheduledTimer"),
            "Timer.scheduledTimer alone freezes during NSMenu tracking"
        )
    }

    func test_pairingPanelUsesCommonModeTimerForCountdown() throws {
        let text = try String(
            contentsOf: duetooSources.appendingPathComponent("PairingPanel.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            text.contains("CommonModeTimer.scheduleRepeating"),
            "PairingPanel countdown must use CommonModeTimer (RunLoop .common)"
        )
        XCTAssertFalse(
            text.contains("countdownTimer = Timer.scheduledTimer"),
            "Timer.scheduledTimer alone freezes during panel/menu tracking"
        )
    }

    func test_statusMenuBuilderUsesPairingMenuTitles() throws {
        let text = try String(
            contentsOf: duetooSources.appendingPathComponent("StatusMenuBuilder.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            text.contains("PairingMenuTitles.pairNewDevice"),
            "Pair New Device title must use PairingMenuTitles for live updates"
        )
        XCTAssertTrue(
            text.contains("StatusMenuItemTag.pairNewDevice"),
            "Pair item must be tagged so the countdown can update title in place"
        )
    }
}
