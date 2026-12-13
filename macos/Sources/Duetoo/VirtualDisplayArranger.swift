import CoreGraphics
import DuetooCore
import Foundation

/// Applies CoreGraphics display configuration so Duetoo panels are independent
/// (not hardware-mirrored) and placed for cursor entry.
///
/// Existing panels that are already independent and to the right of the
/// built-in display are left alone — moving them mid-stream breaks
/// ScreenCaptureKit (frozen after the first frame).
enum VirtualDisplayArranger {
    struct PanelRef {
        var key: String
        var displayID: CGDirectDisplayID
        var logicalWidth: Int
        var logicalHeight: Int
    }

    static func arrange(
        builtIn: CGDirectDisplayID,
        builtInMode: CGDisplayMode?,
        panels: [PanelRef],
        forceReplace: Bool = false,
        log: (String) -> Void
    ) -> Bool {
        let builtInWidth = Int(CGDisplayBounds(builtIn).width)
        let ordered = panels.sorted { lhs, rhs in
            let lPrimary = lhs.key == "primary-mirror"
            let rPrimary = rhs.key == "primary-mirror"
            if lPrimary != rPrimary { return lPrimary && !rPrimary }
            return lhs.key < rhs.key
        }

        let needingFix = forceReplace
            ? ordered
            : ordered.filter { panel in
                !isAlreadyGood(panel, builtInWidth: builtInWidth)
            }
        if needingFix.isEmpty {
            logState(tag: "ok/unchanged", panels: panels, log: log)
            return true
        }

        for option in [CGConfigureOption.forSession, .permanently] {
            for panel in needingFix {
                placeOne(
                    panel: panel,
                    builtIn: builtIn,
                    builtInMode: builtInMode,
                    option: option,
                    log: log
                )
                Thread.sleep(forTimeInterval: 0.12)
            }
            Thread.sleep(forTimeInterval: 0.2)
            if ordered.allSatisfy({
                isAlreadyGood($0, builtInWidth: builtInWidth)
            }) {
                logState(tag: "ok/\(option.rawValue)", panels: panels, log: log)
                return true
            }
            log("Arrangement pass \(option.rawValue) incomplete — retrying")
        }
        logState(tag: "FAILED", panels: panels, log: log)
        return false
    }

    private static func isAlreadyGood(
        _ panel: PanelRef,
        builtInWidth: Int
    ) -> Bool {
        let active = CGDisplayIsActive(panel.displayID) != 0
        let hw = CGDisplayIsInHWMirrorSet(panel.displayID) != 0
        let x = Int(CGDisplayBounds(panel.displayID).origin.x)
        return DisplayArrangementPolicy.isIndependentPanel(
            isActive: active,
            isHardwareMirrored: hw
        ) && DisplayArrangementPolicy.originsAreToTheRight(
            builtInWidthPoints: builtInWidth,
            panelOriginXs: [x]
        )
    }

    private static func placeOne(
        panel: PanelRef,
        builtIn: CGDirectDisplayID,
        builtInMode: CGDisplayMode?,
        option: CGConfigureOption,
        log: (String) -> Void
    ) {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success,
              let config else {
            log("CGBeginDisplayConfiguration failed")
            return
        }
        let noMirrorParent = CGDirectDisplayID(0)
        _ = CGConfigureDisplayMirrorOfDisplay(
            config,
            panel.displayID,
            noMirrorParent
        )
        _ = CGConfigureDisplayMirrorOfDisplay(config, builtIn, noMirrorParent)
        let maxX = desktopMaxX(excluding: panel.displayID)
        _ = CGConfigureDisplayOrigin(
            config,
            panel.displayID,
            Int32(maxX),
            0
        )
        if let mode = builtInMode {
            CGConfigureDisplayWithDisplayMode(config, builtIn, mode, nil)
        }
        let result = CGCompleteDisplayConfiguration(config, option)
        log(
            "Place \(panel.key) x=\(maxX) option=\(option.rawValue) " +
            "result=\(result.rawValue)"
        )
    }

    private static func desktopMaxX(excluding displayID: CGDirectDisplayID) -> Int {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        CGGetActiveDisplayList(16, &ids, &count)
        var maxX = 0
        for i in 0..<Int(count) {
            let id = ids[i]
            if id == displayID { continue }
            let b = CGDisplayBounds(id)
            maxX = max(maxX, Int(b.origin.x + b.size.width))
        }
        return maxX
    }

    private static func logState(
        tag: String,
        panels: [PanelRef],
        log: (String) -> Void
    ) {
        for panel in panels {
            let active = CGDisplayIsActive(panel.displayID) != 0
            let hw = CGDisplayIsInHWMirrorSet(panel.displayID) != 0
            let bounds = CGDisplayBounds(panel.displayID)
            log(
                "Arrangement[\(tag)] \(panel.key) id=\(panel.displayID) " +
                "active=\(active) hwMirror=\(hw) " +
                String(
                    format: "bounds=(%.0f,%.0f %.0fx%.0f)",
                    bounds.origin.x,
                    bounds.origin.y,
                    bounds.size.width,
                    bounds.size.height
                )
            )
        }
    }
}
