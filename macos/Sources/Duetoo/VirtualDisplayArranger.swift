import CoreGraphics
import DuetooCore
import Foundation

/// Applies CoreGraphics display configuration so Duetoo panels are independent
/// and placed past the physical desktop (built-in + HDMI) using a **session**
/// frozen anchor. Identity comes from vendor/product — never origin heuristics.
enum VirtualDisplayArranger {
    struct PanelRef {
        var key: String
        var displayID: CGDirectDisplayID
        var logicalWidth: Int
        var logicalHeight: Int
    }

    static func arrange( // swiftlint:disable:this function_body_length
        builtIn: CGDirectDisplayID,
        builtInMode: CGDisplayMode?,
        builtInOriginX: Int32? = nil,
        builtInOriginY: Int32? = nil,
        panels: [PanelRef],
        /// Physical maxX captured before any Duetoo virtual existed.
        sessionPhysicalAnchorMaxX: Int,
        forceReplace: Bool = false,
        log: (String) -> Void
    ) -> Bool {
        ActiveDisplayCatalog.logInventory("arrange-before")
        let frozenAnchor = max(sessionPhysicalAnchorMaxX, 0)
        let physicalRects = ActiveDisplayCatalog.snapshots()
            .filter { $0.role != .duetooVirtual }
            .map {
                DisplayArrangementPolicy.Rect(
                    x: $0.originX,
                    y: $0.originY,
                    width: $0.widthPoints,
                    height: $0.heightPoints
                )
            }
        log(
            "Arrangement frozenAnchor=\(frozenAnchor) " +
            "physicalCount=\(physicalRects.count) forceReplace=\(forceReplace)"
        )

        let ordered = panels.sorted { lhs, rhs in
            let lPrimary = lhs.key == "primary-mirror"
            let rPrimary = rhs.key == "primary-mirror"
            if lPrimary != rPrimary { return lPrimary && !rPrimary }
            return lhs.key < rhs.key
        }

        let needingFix = forceReplace
            ? ordered
            : ordered.filter { panel in
                !isAlreadyGood(
                    panel,
                    frozenAnchor: frozenAnchor,
                    physical: physicalRects
                )
            }
        if needingFix.isEmpty {
            logState(tag: "ok/unchanged", panels: panels, log: log)
            return true
        }

        // Always re-lay the full ordered set from the session anchor so a new
        // Extend cannot land on top of Mirror or into an HDMI/builtin gap.
        let placeSet = forceReplace || needingFix.count == ordered.count
            ? ordered
            : needingFix

        // Prefer session anchor, but never land under a shoved laptop panel.
        let livePhysicalMax = physicalRects.map { $0.x + $0.width }.max() ?? 0
        let startX = max(frozenAnchor, livePhysicalMax)

        for option in [CGConfigureOption.forSession, .permanently] {
            placeAll(
                panels: placeSet,
                startingAt: startX,
                builtIn: builtIn,
                builtInMode: builtInMode,
                builtInOriginX: builtInOriginX,
                builtInOriginY: builtInOriginY,
                option: option,
                log: log
            )
            Thread.sleep(forTimeInterval: 0.35)
            let livePhysical = ActiveDisplayCatalog.snapshots()
                .filter { $0.role != .duetooVirtual }
                .map {
                    DisplayArrangementPolicy.Rect(
                        x: $0.originX,
                        y: $0.originY,
                        width: $0.widthPoints,
                        height: $0.heightPoints
                    )
                }
            if ordered.allSatisfy({
                isAlreadyGood(
                    $0,
                    frozenAnchor: frozenAnchor,
                    physical: livePhysical
                )
            }) {
                logState(tag: "ok/\(option.rawValue)", panels: panels, log: log)
                ActiveDisplayCatalog.logInventory("arrange-after")
                return true
            }
            log("Arrangement pass \(option.rawValue) incomplete — retrying")
        }
        logState(tag: "FAILED", panels: panels, log: log)
        ActiveDisplayCatalog.logInventory("arrange-failed")
        return false
    }

    private static func isAlreadyGood(
        _ panel: PanelRef,
        frozenAnchor: Int,
        physical: [DisplayArrangementPolicy.Rect]
    ) -> Bool {
        let active = CGDisplayIsActive(panel.displayID) != 0
        let hw = CGDisplayIsInHWMirrorSet(panel.displayID) != 0
        let bounds = CGDisplayBounds(panel.displayID)
        let vendor = CGDisplayVendorNumber(panel.displayID)
        let product = CGDisplayModelNumber(panel.displayID)
        let isOurs = DisplayIdentityPolicy.isDuetooVirtual(
            vendorID: vendor,
            productID: product
        )
        let panelRect = DisplayArrangementPolicy.Rect(
            x: Int(bounds.origin.x),
            y: Int(bounds.origin.y),
            width: Int(bounds.size.width),
            height: Int(bounds.size.height)
        )
        let placementOK = DisplayArrangementPolicy.isAcceptableVirtualPlacement(
            panel: panelRect,
            sessionPhysicalAnchorMaxX: frozenAnchor,
            physical: physical
        )
        return isOurs
            && DisplayArrangementPolicy.isIndependentPanel(
                isActive: active,
                isHardwareMirrored: hw
            )
            && placementOK
    }

    /// Place every panel in one configuration transaction so macOS cannot
    /// shove panel N while we are placing panel N+1.
    private static func placeAll( // swiftlint:disable:this function_parameter_count
        panels: [PanelRef],
        startingAt: Int,
        builtIn: CGDirectDisplayID,
        builtInMode: CGDisplayMode?,
        builtInOriginX: Int32?,
        builtInOriginY: Int32?,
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
        var cursorX = startingAt
        for panel in panels {
            _ = CGConfigureDisplayMirrorOfDisplay(
                config,
                panel.displayID,
                noMirrorParent
            )
            _ = CGConfigureDisplayOrigin(
                config,
                panel.displayID,
                Int32(cursorX),
                0
            )
            log(
                "Place \(panel.key) requestedX=\(cursorX) " +
                "option=\(option.rawValue)"
            )
            cursorX += max(panel.logicalWidth, 1)
        }
        // Re-assert laptop mode+origin only — never touch HDMI.
        if CGDisplayIsBuiltin(builtIn) != 0 {
            if let ox = builtInOriginX, let oy = builtInOriginY {
                _ = CGConfigureDisplayOrigin(config, builtIn, ox, oy)
            }
            if let mode = builtInMode {
                CGConfigureDisplayWithDisplayMode(config, builtIn, mode, nil)
            }
        }
        let result = CGCompleteDisplayConfiguration(config, option)
        for panel in panels {
            let final = CGDisplayBounds(panel.displayID)
            log(
                "Place \(panel.key) final=" +
                String(
                    format: "(%.0f,%.0f) result=%d",
                    final.origin.x,
                    final.origin.y,
                    result.rawValue
                )
            )
        }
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
            let vendor = CGDisplayVendorNumber(panel.displayID)
            let product = CGDisplayModelNumber(panel.displayID)
            log(
                "Arrangement[\(tag)] \(panel.key) id=\(panel.displayID) " +
                "active=\(active) hwMirror=\(hw) " +
                String(format: "vendor=0x%04x product=0x%04x ", vendor, product) +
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
