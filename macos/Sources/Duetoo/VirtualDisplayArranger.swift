import CoreGraphics
import DuetooCore
import Foundation

/// Applies CoreGraphics display configuration so Duetoo panels are independent
/// and placed past the physical desktop (built-in + HDMI) using a **session**
/// frozen anchor. Identity comes from vendor/product — never origin heuristics.
///
/// Every configure transaction must re-assert **all** physical pins (HDMI +
/// built-in). Touching only the laptop drops HDMI from the active set
/// (Mostafa scramble: builtin→main@0, Extend parked on HDMI).
enum VirtualDisplayArranger { // swiftlint:disable:this type_body_length
    struct PanelRef {
        var key: String
        var displayID: CGDirectDisplayID
        var logicalWidth: Int
        var logicalHeight: Int
        var placement: DisplayArrangementPolicy.PanelPlacement

        init(
            key: String,
            displayID: CGDirectDisplayID,
            logicalWidth: Int,
            logicalHeight: Int,
            placement: DisplayArrangementPolicy.PanelPlacement? = nil
        ) {
            self.key = key
            self.displayID = displayID
            self.logicalWidth = logicalWidth
            self.logicalHeight = logicalHeight
            self.placement = placement
                ?? DisplayArrangementPolicy.placement(forSourceKey: key)
        }
    }

    static func arrange( // swiftlint:disable:this function_body_length
        builtIn: CGDirectDisplayID,
        builtInMode: CGDisplayMode?,
        builtInOriginX: Int32? = nil,
        builtInOriginY: Int32? = nil,
        physicalPins: [DisplayIdentityPolicy.PhysicalPin] = [],
        panels: [PanelRef],
        /// Physical maxX captured before any Duetoo virtual existed.
        sessionPhysicalAnchorMaxX: Int,
        /// Main workspace id — Mirror panels hardware-mirror onto this.
        mirrorTargetID: CGDirectDisplayID? = nil,
        forceReplace: Bool = false,
        log: (String) -> Void
    ) -> Bool {
        ActiveDisplayCatalog.logInventory("arrange-before")
        let frozenAnchor = max(sessionPhysicalAnchorMaxX, 0)
        let mirrorTarget = mirrorTargetID ?? ActiveDisplayCatalog.mirrorCaptureID()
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
            "physicalCount=\(physicalRects.count) " +
            "pins=\(physicalPins.count) mirrorTarget=\(mirrorTarget) " +
            "forceReplace=\(forceReplace)"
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
                    physical: physicalRects,
                    mirrorTarget: mirrorTarget
                )
            }
        if needingFix.isEmpty {
            let live = ActiveDisplayCatalog.snapshots()
            if physicalPins.isEmpty
                || DisplayArrangementPolicy.physicalPinsPreserved(
                    pins: physicalPins,
                    live: live
                ) {
                logState(tag: "ok/unchanged", panels: panels, log: log)
                return true
            }
            log("Physical pins drifted with panels OK — re-pinning")
        }

        // Always re-lay the full ordered set from the session anchor so a new
        // Extend cannot land on top of Mirror or into an HDMI/builtin gap.
        let placeSet = forceReplace || needingFix.count == ordered.count
            || needingFix.isEmpty
            ? ordered
            : needingFix

        var lastFailedX: Int?
        let extendOnly = placeSet.filter {
            $0.placement == .independentExtend
        }
        let widest = extendOnly.map(\.logicalWidth).max() ?? 1228
        for attempt in 0..<4 {
            let livePhysical = ActiveDisplayCatalog.snapshots()
                .filter { $0.role != .duetooVirtual }
            let livePhysicalMax = livePhysical
                .map { $0.originX + $0.widthPoints }
                .max() ?? 0
            let startX = DisplayArrangementPolicy.placementStartX(
                sessionAnchorMaxX: frozenAnchor,
                livePhysicalMaxX: livePhysicalMax,
                attempt: attempt,
                lastFailedOriginX: lastFailedX,
                failedPanelWidth: widest
            )
            let option: CGConfigureOption = .forSession
            placeAll(
                panels: placeSet,
                startingAt: startX,
                mirrorTarget: mirrorTarget,
                builtIn: builtIn,
                builtInMode: builtInMode,
                builtInOriginX: builtInOriginX,
                builtInOriginY: builtInOriginY,
                physicalPins: physicalPins,
                option: option,
                log: log
            )
            // Pump main briefly so Complete callbacks land. MatePad Round 8:
            // longer mirror settle did not make a0 attach (8/8 still a1) — keep
            // a cheap pump only; a0→a1 retry is the expected Mirror path.
            DisplaySettle.wait(0.05)
            let liveSnaps = ActiveDisplayCatalog.snapshots()
            let livePhysicalRects = liveSnaps
                .filter { $0.role != .duetooVirtual }
                .map {
                    DisplayArrangementPolicy.Rect(
                        x: $0.originX,
                        y: $0.originY,
                        width: $0.widthPoints,
                        height: $0.heightPoints
                    )
                }
            let panelsOK = ordered.allSatisfy {
                isAlreadyGood(
                    $0,
                    frozenAnchor: frozenAnchor,
                    physical: livePhysicalRects,
                    mirrorTarget: mirrorTarget
                )
            }
            let pinsOK = physicalPins.isEmpty
                || DisplayArrangementPolicy.physicalPinsPreserved(
                    pins: physicalPins,
                    live: liveSnaps
                )
            if panelsOK && pinsOK {
                logState(tag: "ok/\(option.rawValue)/a\(attempt)", panels: panels, log: log)
                ActiveDisplayCatalog.logInventory("arrange-after")
                return true
            }
            if let first = extendOnly.first {
                let bounds = CGDisplayBounds(first.displayID)
                lastFailedX = Int(bounds.origin.x)
            }
            log(
                "Arrangement pass \(option.rawValue) a\(attempt) incomplete " +
                "panelsOK=\(panelsOK) pinsOK=\(pinsOK) — retrying"
            )
        }
        logState(tag: "FAILED", panels: panels, log: log)
        ActiveDisplayCatalog.logInventory("arrange-failed")
        return false
    }

    private static func isAlreadyGood(
        _ panel: PanelRef,
        frozenAnchor: Int,
        physical: [DisplayArrangementPolicy.Rect],
        mirrorTarget: CGDirectDisplayID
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
        guard isOurs else { return false }
        switch panel.placement {
        case .hardwareMirrorOfMain:
            let mainBounds = CGDisplayBounds(mirrorTarget)
            let panelRect = DisplayArrangementPolicy.Rect(
                x: Int(bounds.origin.x),
                y: Int(bounds.origin.y),
                width: Int(bounds.size.width),
                height: Int(bounds.size.height)
            )
            let mainRect = DisplayArrangementPolicy.Rect(
                x: Int(mainBounds.origin.x),
                y: Int(mainBounds.origin.y),
                width: Int(mainBounds.size.width),
                height: Int(mainBounds.size.height)
            )
            let mirrors = CGDisplayMirrorsDisplay(panel.displayID)
            return DisplayArrangementPolicy.isAcceptableMirrorAttachment(
                mirrorsDisplayID: mirrors,
                mainDisplayID: mirrorTarget,
                panelBounds: panelRect,
                mainBounds: mainRect
            )
        case .independentExtend:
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
            return DisplayArrangementPolicy.isIndependentPanel(
                isActive: active,
                isHardwareMirrored: hw
            ) && placementOK
        }
    }

    /// Place every panel in one configuration transaction so macOS cannot
    /// shove panel N while we are placing panel N+1. Always re-pin physicals.
    private static func placeAll( // swiftlint:disable:this function_parameter_count
        panels: [PanelRef],
        startingAt: Int,
        mirrorTarget: CGDirectDisplayID,
        builtIn: CGDirectDisplayID,
        builtInMode: CGDisplayMode?,
        builtInOriginX: Int32?,
        builtInOriginY: Int32?,
        physicalPins: [DisplayIdentityPolicy.PhysicalPin],
        option: CGConfigureOption,
        log: (String) -> Void
    ) {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success,
              let config else {
            log("CGBeginDisplayConfiguration failed")
            return
        }
        placeVirtualPanels(
            panels: panels,
            startingAt: startingAt,
            mirrorTarget: mirrorTarget,
            config: config,
            log: log
        )
        // Re-assert every physical pin by identity (HDMI + built-in).
        // Omitting HDMI from the transaction is what dropped it from the
        // active list and scrambled the desk (builtin main@0, Extend@1512).
        pinPhysicalDisplays(
            config: config,
            builtIn: builtIn,
            builtInMode: builtInMode,
            builtInOriginX: builtInOriginX,
            builtInOriginY: builtInOriginY,
            physicalPins: physicalPins,
            log: log
        )
        let result = CGCompleteDisplayConfiguration(config, option)
        logPlaceResults(
            panels: panels,
            mirrorTarget: mirrorTarget,
            configResult: result.rawValue,
            log: log
        )
    }

    /// Updates one virtual display's real CoreGraphics origin in a single clean
    /// transaction without touching any physical display's mode or origin.
    @discardableResult
    static func setDisplayOrigin(
        displayID: CGDirectDisplayID,
        originX: Int32,
        originY: Int32,
        log: (String) -> Void
    ) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success,
              let config else {
            log("setDisplayOrigin: CGBeginDisplayConfiguration failed")
            return false
        }
        _ = CGConfigureDisplayOrigin(config, displayID, originX, originY)
        let result = CGCompleteDisplayConfiguration(config, .forSession)
        log("setDisplayOrigin id=\(displayID) origin=(\(originX),\(originY)) result=\(result.rawValue)")
        return result == .success
    }

    private static func logPlaceResults(
        panels: [PanelRef],
        mirrorTarget: CGDirectDisplayID,
        configResult: Int32,
        log: (String) -> Void
    ) {
        for panel in panels {
            // Poll mirror attachment — a single immediate read is often stale.
            if panel.placement == .hardwareMirrorOfMain {
                _ = DisplaySettle.waitUntil(timeout: 0.4, poll: 0.05) {
                    CGDisplayMirrorsDisplay(panel.displayID) == mirrorTarget
                }
            }
            let final = CGDisplayBounds(panel.displayID)
            let hw = CGDisplayIsInHWMirrorSet(panel.displayID) != 0
            let mirrors = CGDisplayMirrorsDisplay(panel.displayID)
            log(
                "Place \(panel.key) placement=\(panel.placement.rawValue) " +
                "hwMirror=\(hw) mirrors=\(mirrors) final=" +
                String(
                    format: "(%.0f,%.0f) result=%d",
                    final.origin.x,
                    final.origin.y,
                    configResult
                )
            )
            guard panel.placement == .hardwareMirrorOfMain else { continue }
            let mainBounds = CGDisplayBounds(mirrorTarget)
            log(
                DisplayArrangementPolicy.mirrorAttachmentDiagnostic(
                    mirrorsDisplayID: mirrors,
                    mainDisplayID: mirrorTarget,
                    panelBounds: DisplayArrangementPolicy.Rect(
                        x: Int(final.origin.x),
                        y: Int(final.origin.y),
                        width: Int(final.size.width),
                        height: Int(final.size.height)
                    ),
                    mainBounds: DisplayArrangementPolicy.Rect(
                        x: Int(mainBounds.origin.x),
                        y: Int(mainBounds.origin.y),
                        width: Int(mainBounds.size.width),
                        height: Int(mainBounds.size.height)
                    )
                )
            )
        }
    }

    private static func placeVirtualPanels(
        panels: [PanelRef],
        startingAt: Int,
        mirrorTarget: CGDirectDisplayID,
        config: CGDisplayConfigRef,
        log: (String) -> Void
    ) {
        let noMirrorParent = CGDirectDisplayID(0)
        var cursorX = startingAt
        for panel in panels {
            switch panel.placement {
            case .hardwareMirrorOfMain:
                // Spec 016 Mirror captures main — attach virtual as HW mirror
                // of main so System Settings shows Mirror (not Extend) and the
                // cursor cannot enter a phantom desktop to the right.
                _ = CGConfigureDisplayMirrorOfDisplay(
                    config, panel.displayID, mirrorTarget
                )
                log(
                    "Attach \(panel.key) hardwareMirrorOf main=\(mirrorTarget)"
                )
            case .independentExtend:
                _ = CGConfigureDisplayMirrorOfDisplay(
                    config, panel.displayID, noMirrorParent
                )
                _ = CGConfigureDisplayOrigin(
                    config, panel.displayID, Int32(cursorX), 0
                )
                log("Place \(panel.key) requestedX=\(cursorX)")
                cursorX += max(panel.logicalWidth, 1)
            }
        }
    }

    private static func pinPhysicalDisplays( // swiftlint:disable:this function_parameter_count
        config: CGDisplayConfigRef,
        builtIn: CGDirectDisplayID,
        builtInMode: CGDisplayMode?,
        builtInOriginX: Int32?,
        builtInOriginY: Int32?,
        physicalPins: [DisplayIdentityPolicy.PhysicalPin],
        log: (String) -> Void
    ) {
        let live = ActiveDisplayCatalog.snapshots()
        let noMirrorParent = CGDirectDisplayID(0)
        if physicalPins.isEmpty {
            pinBuiltInOnly(
                config: config,
                builtIn: builtIn,
                builtInMode: builtInMode,
                builtInOriginX: builtInOriginX,
                builtInOriginY: builtInOriginY
            )
            return
        }
        for pin in physicalPins {
            guard let snap = DisplayIdentityPolicy.match(pin: pin, in: live) else {
                log(
                    "Pin missing vendor=0x\(String(pin.vendorID, radix: 16)) " +
                    "product=0x\(String(pin.productID, radix: 16)) " +
                    "serial=\(pin.serial) — cannot re-assert"
                )
                continue
            }
            let id = CGDirectDisplayID(snap.id)
            let isCurrentlyMirrored = CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay
            if isCurrentlyMirrored {
                _ = CGConfigureDisplayMirrorOfDisplay(config, id, noMirrorParent)
            }
            let needsOrigin = snap.originX != pin.originX || snap.originY != pin.originY
            if needsOrigin {
                _ = CGConfigureDisplayOrigin(
                    config, id, Int32(pin.originX), Int32(pin.originY)
                )
            }
            if pin.isBuiltin, let mode = builtInMode, id == builtIn,
               let liveMode = CGDisplayCopyDisplayMode(id),
               liveMode.ioDisplayModeID != mode.ioDisplayModeID {
                CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
            }
            log(
                "Pin \(pin.isBuiltin ? "builtin" : "external") " +
                "id=\(id) origin=(\(pin.originX),\(pin.originY)) " +
                "changed=\(isCurrentlyMirrored || needsOrigin)"
            )
        }
    }

    private static func pinBuiltInOnly(
        config: CGDisplayConfigRef,
        builtIn: CGDirectDisplayID,
        builtInMode: CGDisplayMode?,
        builtInOriginX: Int32?,
        builtInOriginY: Int32?
    ) {
        if CGDisplayIsBuiltin(builtIn) != 0 {
            let bounds = CGDisplayBounds(builtIn)
            if let ox = builtInOriginX, let oy = builtInOriginY,
               Int32(bounds.origin.x) != ox || Int32(bounds.origin.y) != oy {
                _ = CGConfigureDisplayOrigin(config, builtIn, ox, oy)
            }
            if let mode = builtInMode,
               let liveMode = CGDisplayCopyDisplayMode(builtIn),
               liveMode.ioDisplayModeID != mode.ioDisplayModeID {
                CGConfigureDisplayWithDisplayMode(config, builtIn, mode, nil)
            }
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
