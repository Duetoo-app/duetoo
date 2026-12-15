import Foundation
import CoreGraphics
import CoreVideo
import DuetooCore

// Teardown retain/reconcile paths push this file over the default 500-line
// soft cap; type_body_length is already waived for the same reason.
// swiftlint:disable file_length

/// Manages one or more concurrent Duetoo virtual displays (Spec 014).
class VirtualDisplayManager { // swiftlint:disable:this type_body_length
    private struct Panel {
        var virtualDisplay: AnyObject
        var displayID: CGDirectDisplayID
        var name: String
        var logicalWidth: Int
        var logicalHeight: Int
        var placement: DisplayArrangementPolicy.PanelPlacement
    }

    private var panels: [String: Panel] = [:]
    private var savedBuiltInID: CGDirectDisplayID?
    private var savedBuiltInMode: CGDisplayMode?
    private var savedBuiltInOriginX: Int32?
    private var savedBuiltInOriginY: Int32?
    /// Physical desktop maxX before any Duetoo virtual — used for all places.
    private var savedPhysicalAnchorMaxX: Int?
    /// HDMI + built-in origins frozen before any virtual — re-asserted by
    /// vendor/product/serial on every arrange (Spec 014 identity targeting).
    private var savedPhysicalPins: [DisplayIdentityPolicy.PhysicalPin] = []
    /// Keys released but still possibly visible in System Settings until WS
    /// finishes tearing down the CGVirtualDisplay. Value = last known CG id.
    private(set) var pendingTeardown: [String: CGDirectDisplayID] = [:]
    /// Failed/removed CGVirtualDisplay retains; drop to ask WS to remove.
    private var retainedForTeardown: [CGDirectDisplayID: AnyObject] = [:]
    private var nextSerial: UInt32 = 1
    private var lastDestroyAt: Date?

    var pendingTeardownKeys: Set<String> { Set(pendingTeardown.keys) }

    deinit { removeAllDisplays() }

    func createDisplay(width: Int, height: Int, scale: Int) -> CGDirectDisplayID? {
        createDisplayDetailed(
            key: DisplaySourceID.primaryMirror.raw,
            name: DisplayModePolicy.primaryDisplayName,
            width: width,
            height: height,
            scale: scale
        ).displayID
    }

    func createDisplay(
        key: String,
        name: String,
        width: Int,
        height: Int,
        scale: Int
    ) -> CGDirectDisplayID? {
        createDisplayDetailed(
            key: key,
            name: name,
            width: width,
            height: height,
            scale: scale
        ).displayID
    }

    func createDisplayDetailed(
        key: String,
        name: String,
        width: Int,
        height: Int,
        scale: Int
    ) -> VirtualDisplayCreateResult {
        removeDisplay(key: key)
        settleAfterDestroyIfNeeded()
        if panels.isEmpty { rememberBuiltInMode() }
        let first = attemptCreate(
            key: key,
            name: name,
            width: width,
            height: height,
            scale: scale
        )
        if first.displayID != nil { return first }
        DuetooLog.log(
            "Virtual display create retry after: \(first.failureReason ?? "unknown")"
        )
        Thread.sleep(forTimeInterval: 0.55)
        return attemptCreate(
            key: key,
            name: name,
            width: width,
            height: height,
            scale: scale
        )
    }

    private func attemptCreate(
        key: String,
        name: String,
        width: Int,
        height: Int,
        scale: Int
    ) -> VirtualDisplayCreateResult {
        let pixelsWide = UInt32(width * scale)
        let pixelsHigh = UInt32(height * scale)
        let serial = nextSerial
        nextSerial &+= 1
        DuetooLog.log(
            "Creating virtual display [\(key)] \(name): " +
            "\(width)x\(height) @ \(scale)x (\(pixelsWide)x\(pixelsHigh)) " +
            "serial=\(serial)"
        )
        guard width > 0, height > 0, scale > 0 else {
            return .failed("invalid size \(width)x\(height) @\(scale)x")
        }
        guard let descriptor = VirtualDisplayFactory.makeDescriptor(
            name: name,
            pixelsWide: pixelsWide,
            pixelsHigh: pixelsHigh,
            serial: serial
        ) else {
            return .failed("CGVirtualDisplayDescriptor alloc/init failed")
        }
        guard let display = VirtualDisplayFactory.makeDisplay(descriptor: descriptor)
        else {
            return .failed(
                "CGVirtualDisplay initWithDescriptor failed " +
                "(spawnProxy/WindowServer; often recreate-too-soon after destroy)"
            )
        }
        guard let settings = VirtualDisplayFactory.makeSettings(
            width: width,
            height: height,
            scale: scale
        ) else {
            return .failed("CGVirtualDisplayMode/Settings alloc failed")
        }
        guard VirtualDisplayFactory.applySettings(settings, to: display) else {
            return .failed(
                "applySettings failed for \(width)x\(height) @\(scale)x " +
                "maxPixels=\(pixelsWide)x\(pixelsHigh)"
            )
        }
        return finalizeCreatedPanel(
            key: key,
            name: name,
            width: width,
            height: height,
            display: display
        )
    }

    private func finalizeCreatedPanel(
        key: String,
        name: String,
        width: Int,
        height: Int,
        display: NSObject
    ) -> VirtualDisplayCreateResult {
        guard let idNumber = display.value(forKey: "displayID") as? NSNumber else {
            return .failed("virtual display missing displayID after applySettings")
        }
        let displayID = CGDirectDisplayID(idNumber.uint32Value)
        guard displayID != 0 else {
            return .failed("virtual displayID was 0 after applySettings")
        }
        let placement = DisplayArrangementPolicy.placement(forSourceKey: key)
        panels[key] = Panel(
            virtualDisplay: display,
            displayID: displayID,
            name: name,
            logicalWidth: width,
            logicalHeight: height,
            placement: placement
        )
        pendingTeardown.removeValue(forKey: key)
        // Always re-lay every panel from the session physical anchor so a new
        // Extend cannot wedge into an HDMI/builtin gap left by a prior place.
        // Mirror panels attach as HW mirrors of main (not independent desktops).
        guard arrangeAsIndependentPanels(forceReplace: true) else {
            // Do not leak the CGVirtualDisplay across create retries: track
            // pendingTeardown then drop the retain so WS tears it down
            // (Mostafa id=41 orphan had neither tracking nor a release).
            if let failed = panels.removeValue(forKey: key) {
                trackForTeardown(key: key, panel: failed)
                releaseRetained(displayID: failed.displayID)
            }
            lastDestroyAt = Date()
            if !panels.isEmpty {
                _ = arrangeAsIndependentPanels(forceReplace: true)
            }
            let reason = placement == .hardwareMirrorOfMain
                ? DisplayArrangementPolicy.mirrorAttachmentFailureReason
                : DisplayArrangementPolicy.hardwareMirrorFailureReason
            return .failed(reason)
        }
        Thread.sleep(forTimeInterval: 0.25)
        let bounds = CGDisplayBounds(displayID)
        DuetooLog.log(
            "Virtual display [\(key)] created id=\(displayID) " +
            String(
                format: "bounds=(%.0f,%.0f %.0fx%.0f)",
                bounds.origin.x,
                bounds.origin.y,
                bounds.size.width,
                bounds.size.height
            )
        )
        return .ok(displayID)
    }

    func removeDisplay(key: String) {
        // Release any prior failed-create retain for this key before a retry.
        if let priorID = pendingTeardown[key] {
            releaseRetained(displayID: priorID)
        }
        guard let removed = panels.removeValue(forKey: key) else { return }
        trackForTeardown(key: key, panel: removed)
        // Drop immediately so the panel leaves the desktop; pendingTeardown
        // tracks the id until System Settings catches up.
        releaseRetained(displayID: removed.displayID)
        lastDestroyAt = Date()
        DuetooLog.log(
            "Removing virtual display [\(key)] id=\(removed.displayID) " +
            "(pending System Settings)"
        )
        if panels.isEmpty {
            restoreBuiltInMode()
        } else {
            // Sibling teardown often shoves remaining panels to negative X.
            // Force a re-place after a short settle (don't trust "already good").
            Thread.sleep(forTimeInterval: 0.2)
            _ = arrangeAsIndependentPanels(forceReplace: true)
        }
    }

    func removeAllDisplays() {
        let keys = Array(panels.keys)
        for key in keys {
            if let removed = panels.removeValue(forKey: key) {
                trackForTeardown(key: key, panel: removed)
                releaseRetained(displayID: removed.displayID)
            }
        }
        drainAllRetained()
        if !keys.isEmpty {
            lastDestroyAt = Date()
            DuetooLog.log("Removing all virtual displays (\(keys.count))")
            restoreBuiltInMode()
        }
    }

    var expectedReconcilePanels: [DisplayReconcilePolicy.ExpectedPanel] {
        panels.map {
            .init(key: $0.key, placement: $0.value.placement)
        }
    }

    func liveVirtualsForReconcile() -> [DisplayReconcilePolicy.LiveVirtual] {
        var byID = Dictionary(
            uniqueKeysWithValues: panels.map { ($0.value.displayID, $0.key) }
        )
        for (key, id) in pendingTeardown {
            byID[id] = byID[id] ?? key
        }
        return DisplayIdentityPolicy.duetooVirtualDisplays(
            ActiveDisplayCatalog.snapshots()
        ).map { snap in
            let id = CGDirectDisplayID(snap.id)
            return DisplayReconcilePolicy.LiveVirtual(
                displayID: snap.id,
                serial: snap.serial,
                isActive: CGDisplayIsActive(id) != 0,
                isHardwareMirrored: CGDisplayIsInHWMirrorSet(id) != 0,
                originX: snap.originX,
                key: byID[id]
            )
        }
    }

    /// Re-apply arrangement after display reconfiguration (Mirror HW attach +
    /// Extend placement + physical pins). Returns reconcile issues.
    @discardableResult
    func reconcileAfterReconfiguration() -> [DisplayReconcilePolicy.Issue] {
        pruneConfirmedTeardowns()
        let issues = DisplayReconcilePolicy.issues(
            expected: expectedReconcilePanels,
            live: liveVirtualsForReconcile(),
            pendingTeardownKeys: pendingTeardownKeys,
            sessionPhysicalAnchorMaxX: savedPhysicalAnchorMaxX ?? 0
        )
        applyReconcileActions(
            DisplayReconcilePolicy.actions(for: issues),
            issues: issues
        )
        return issues
    }

    private func pruneConfirmedTeardowns() {
        let liveIDs = Set(
            DisplayIdentityPolicy.duetooVirtualDisplays(
                ActiveDisplayCatalog.snapshots()
            ).map { CGDirectDisplayID($0.id) }
        )
        let confirmed = pendingTeardown.filter { !liveIDs.contains($0.value) }
        for key in confirmed.keys {
            pendingTeardown.removeValue(forKey: key)
        }
        guard !confirmed.isEmpty else { return }
        DuetooLog.log(
            "Teardown confirmed gone from System Settings: " +
            confirmed.keys.sorted().joined(separator: ",")
        )
    }

    private func applyReconcileActions(
        _ actions: [DisplayReconcilePolicy.Action],
        issues: [DisplayReconcilePolicy.Issue]
    ) {
        for action in actions {
            switch action {
            case .rearrange:
                _ = arrangeAsIndependentPanels(forceReplace: true)
            case .logInventory:
                ActiveDisplayCatalog.logInventory("reconcile")
                for issue in issues {
                    DuetooLog.log("Reconcile issue: \(issue)")
                }
            case .refreshDeviceMenu:
                break
            case .drainPendingTeardowns:
                for id in pendingTeardown.values {
                    releaseRetained(displayID: id)
                }
            case .releaseOrphan(let displayID):
                releaseOrphan(displayID: displayID)
            }
        }
    }

    private func releaseOrphan(displayID: UInt32) {
        let id = CGDirectDisplayID(displayID)
        if releaseRetained(displayID: id) {
            DuetooLog.log("Released orphan virtual id=\(displayID)")
        } else {
            DuetooLog.log(
                "Orphan virtual id=\(displayID) has no retained owner"
            )
        }
    }

    private func trackForTeardown(key: String, panel: Panel) {
        pendingTeardown[key] = panel.displayID
        retainedForTeardown[panel.displayID] = panel.virtualDisplay
    }

    @discardableResult
    private func releaseRetained(displayID: CGDirectDisplayID) -> Bool {
        retainedForTeardown.removeValue(forKey: displayID) != nil
    }

    private func drainAllRetained() {
        retainedForTeardown.removeAll()
    }

    func removeDisplay() { removeAllDisplays() }

    func displayID(for key: String) -> CGDirectDisplayID? {
        panels[key]?.displayID
    }

    var displayID: CGDirectDisplayID? {
        panels[DisplaySourceID.primaryMirror.raw]?.displayID
            ?? panels.values.first?.displayID
    }

    var allDisplayIDs: [CGDirectDisplayID] {
        panels.values.map(\.displayID)
    }

    private func settleAfterDestroyIfNeeded() {
        guard let lastDestroyAt else { return }
        let elapsed = Date().timeIntervalSince(lastDestroyAt)
        let need: TimeInterval = 0.45
        if elapsed < need {
            Thread.sleep(forTimeInterval: need - elapsed)
        }
    }

    private func rememberBuiltInMode() {
        ActiveDisplayCatalog.logInventory("remember-builtin")
        // Prefer the true laptop panel — never confuse HDMI-as-main with built-in.
        let snaps = ActiveDisplayCatalog.snapshots()
        let builtIn = ActiveDisplayCatalog.builtinID() ?? CGMainDisplayID()
        savedBuiltInID = builtIn
        savedBuiltInMode = CGDisplayCopyDisplayMode(builtIn)
        let bounds = CGDisplayBounds(builtIn)
        savedBuiltInOriginX = Int32(bounds.origin.x)
        savedBuiltInOriginY = Int32(bounds.origin.y)
        // Freeze physical anchor once — live maxX grows when OS shoves the laptop.
        let anchor = ActiveDisplayCatalog.physicalDesktopMaxX()
        savedPhysicalAnchorMaxX = anchor
        savedPhysicalPins = DisplayIdentityPolicy.physicalPins(from: snaps)
        if let mode = savedBuiltInMode {
            let kind = CGDisplayIsBuiltin(builtIn) != 0 ? "builtin" : "fallback-main"
            DuetooLog.log(
                "Saved \(kind) \(builtIn) mode \(mode.width)x\(mode.height) " +
                "origin=(\(savedBuiltInOriginX!),\(savedBuiltInOriginY!)) " +
                "sessionPhysicalAnchor=\(anchor) " +
                "physicalPins=\(savedPhysicalPins.count)"
            )
        }
    }

    @discardableResult
    private func arrangeAsIndependentPanels(
        forceReplace: Bool = false
    ) -> Bool {
        guard let builtIn = savedBuiltInID else { return false }
        let anchor = savedPhysicalAnchorMaxX
            ?? ActiveDisplayCatalog.physicalDesktopMaxX()
        let refs = panels.map { key, panel in
            VirtualDisplayArranger.PanelRef(
                key: key,
                displayID: panel.displayID,
                logicalWidth: panel.logicalWidth,
                logicalHeight: panel.logicalHeight,
                placement: panel.placement
            )
        }
        return VirtualDisplayArranger.arrange(
            builtIn: builtIn,
            builtInMode: savedBuiltInMode,
            builtInOriginX: savedBuiltInOriginX,
            builtInOriginY: savedBuiltInOriginY,
            physicalPins: savedPhysicalPins,
            panels: refs,
            sessionPhysicalAnchorMaxX: anchor,
            mirrorTargetID: ActiveDisplayCatalog.mirrorCaptureID(),
            forceReplace: forceReplace,
            log: { DuetooLog.log($0) }
        )
    }

    private func restoreBuiltInMode() {
        defer {
            savedPhysicalAnchorMaxX = nil
            savedBuiltInOriginX = nil
            savedBuiltInOriginY = nil
            savedPhysicalPins = []
            // Keep pendingTeardown until reconcile sees ids gone.
        }
        // Re-assert every physical pin (HDMI + built-in) by identity so a
        // failed mid-session arrange cannot leave builtin-as-main@0.
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return }
        applyRestore(to: config)
        let result = CGCompleteDisplayConfiguration(config, .forSession)
        DuetooLog.log(
            "Restored physical pins=\(savedPhysicalPins.count) " +
            "result=\(result.rawValue)"
        )
        ActiveDisplayCatalog.logInventory("after-restore")
    }

    private func applyRestore(to config: CGDisplayConfigRef) {
        let pins = savedPhysicalPins
        let live = ActiveDisplayCatalog.snapshots()
        let noMirror = CGDirectDisplayID(0)
        if pins.isEmpty {
            applyLegacyBuiltInRestore(config: config, noMirror: noMirror)
            return
        }
        for pin in pins {
            guard let snap = DisplayIdentityPolicy.match(pin: pin, in: live) else {
                DuetooLog.log(
                    "Restore pin missing serial=\(pin.serial) " +
                    "vendor=0x\(String(pin.vendorID, radix: 16))"
                )
                continue
            }
            let id = CGDirectDisplayID(snap.id)
            CGConfigureDisplayMirrorOfDisplay(config, id, noMirror)
            CGConfigureDisplayOrigin(
                config, id, Int32(pin.originX), Int32(pin.originY)
            )
            if pin.isBuiltin,
               let mode = savedBuiltInMode,
               let builtIn = savedBuiltInID,
               id == builtIn {
                CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
            }
        }
    }

    private func applyLegacyBuiltInRestore(
        config: CGDisplayConfigRef,
        noMirror: CGDirectDisplayID
    ) {
        guard let builtIn = savedBuiltInID,
              let mode = savedBuiltInMode,
              CGDisplayIsBuiltin(builtIn) != 0 else {
            DuetooLog.log("Skip restore — no pins and no built-in")
            return
        }
        CGConfigureDisplayMirrorOfDisplay(config, builtIn, noMirror)
        if let ox = savedBuiltInOriginX, let oy = savedBuiltInOriginY {
            CGConfigureDisplayOrigin(config, builtIn, ox, oy)
        }
        CGConfigureDisplayWithDisplayMode(config, builtIn, mode, nil)
    }

    static func availableDisplays() -> [(id: CGDirectDisplayID, name: String)] {
        var displays: [CGDirectDisplayID] = Array(repeating: 0, count: 16)
        var displayCount: UInt32 = 0
        let result = CGGetActiveDisplayList(
            UInt32(displays.count),
            &displays,
            &displayCount
        )
        guard result == .success else { return [] }
        return displays.prefix(Int(displayCount)).map { displayID in
            (id: displayID, name: "Display \(displayID)")
        }
    }
}
