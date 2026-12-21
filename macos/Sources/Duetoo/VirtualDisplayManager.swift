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
    /// Per-id teardown ledger + retains until reconcile drain (Bean Round 5).
    private let teardown = VirtualDisplayTeardownController()
    /// Defers remove / reconcile / nested create while create settles
    /// (Bean Round 6 — RunLoop re-entrancy).
    private let ops = VirtualDisplayOperationGate()
    private var nextSerial: UInt32 = 1
    private var lastDestroyAt: Date?

    var pendingTeardownKeys: Set<String> { teardown.pendingKeys }
    var pendingTeardownIDs: Set<UInt32> { teardown.pendingIDs }
    var isCreateInProgress: Bool { ops.isCreateInProgress }

    /// Hub busy-acquire retries wait here so they do not re-enter mid-create
    /// (Bean Round 8 B1 — delegates to tested `VirtualDisplayOperationGate`).
    func whenCreateIdle(_ work: @escaping () -> Void) {
        ops.whenIdle(work)
    }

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
        // Gate policy lives in Core — busy means hub retries, never alert +
        // orphan deferred create (Bean Round 7 B1).
        if !ops.beginExclusive() {
            DuetooLog.log(
                "Virtual display create busy — hub will retry key=\(key)"
            )
            return .busy
        }
        defer {
            let deferred = DisplayPipelineAcquirePolicy
                .deferredOpsSafeAfterCreate(ops.endExclusive())
            runDeferredOperations(deferred)
        }
        return performCreateDisplayDetailed(
            key: key,
            name: name,
            width: width,
            height: height,
            scale: scale
        )
    }

    private func performCreateDisplayDetailed(
        key: String,
        name: String,
        width: Int,
        height: Int,
        scale: Int
    ) -> VirtualDisplayCreateResult {
        // Same-key replace is part of create — not an external remove.
        removeDisplayNow(key: key)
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
        // Pump the main run loop so descriptor/WS callbacks can finish; do not
        // Thread.sleep on main (blocks teardown — Bean Round 5).
        teardown.drainPendingRetains()
        DisplaySettle.wait(0.55)
        let second = attemptCreate(
            key: key,
            name: name,
            width: width,
            height: height,
            scale: scale
        )
        if second.displayID == nil {
            // Both attempts failed — release promptly (Bean Round 6 NB5).
            teardown.drainPendingRetains()
        }
        return second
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
        // First Place must not run before the virtual is online (Bean NB-b).
        _ = DisplaySettle.waitUntil(timeout: 1.0, poll: 0.05) {
            CGDisplayIsOnline(displayID) != 0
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
        // Clear only this id from the ledger — never erase a prior failed id.
        teardown.markOwned(displayID: displayID, key: key)
        guard arrangeAsIndependentPanels(forceReplace: true) else {
            if let failed = panels.removeValue(forKey: key) {
                // Retain until drain — do not release back-to-back (Bean B1).
                teardown.trackFailure(
                    displayID: failed.displayID,
                    key: key,
                    retain: failed.virtualDisplay as AnyObject
                )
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
        DisplaySettle.wait(0.25)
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

    /// Moves an active independent (Extend) virtual display to a new real pixel origin
    /// in a single CoreGraphics transaction without disturbing physical displays.
    @discardableResult
    func moveDisplay(
        displayID: CGDirectDisplayID,
        originX: Int32,
        originY: Int32
    ) -> Bool {
        guard let panel = panels.values.first(where: { $0.displayID == displayID }),
              panel.placement == .independentExtend
        else { return false }
        return VirtualDisplayArranger.setDisplayOrigin(
            displayID: displayID,
            originX: originX,
            originY: originY,
            log: { DuetooLog.log($0) }
        )
    }

    func removeDisplay(key: String) {
        if ops.deferIfBusy(.remove(key: key)) {
            DuetooLog.log(
                "Virtual display remove deferred during create key=\(key)"
            )
            return
        }
        removeDisplayNow(key: key)
    }

    private func removeDisplayNow(key: String) {
        // Drain retains for this key's pending ids before replacing the panel.
        for id in teardown.pendingIDs where teardown.ledger.key(for: id) == key {
            _ = teardown.release(displayID: id)
        }
        guard let removed = panels.removeValue(forKey: key) else { return }
        // Intentional remove: ledger only — no dead retain+release (Bean R6).
        teardown.trackPending(
            displayID: removed.displayID,
            key: key
        )
        lastDestroyAt = Date()
        DuetooLog.log(
            "Removing virtual display [\(key)] id=\(removed.displayID) " +
            "(pending System Settings)"
        )
        if panels.isEmpty {
            restoreBuiltInMode()
            pruneConfirmedTeardowns()
            scheduleTeardownConfirmPoll()
            return
        }
        // Hold exclusive across RunLoop wait + rearrange (Bean Round 7 NB1).
        withExclusiveWait("remove-\(key)") {
            DisplaySettle.wait(0.2)
            _ = arrangeAsIndependentPanels(forceReplace: true)
        }
        scheduleTeardownConfirmPoll()
    }

    func removeAllDisplays() {
        if ops.deferIfBusy(.removeAll) {
            DuetooLog.log("Virtual display removeAll deferred during create")
            return
        }
        removeAllDisplaysNow()
    }

    private func removeAllDisplaysNow() {
        let keys = Array(panels.keys)
        for key in keys {
            if let removed = panels.removeValue(forKey: key) {
                teardown.trackPending(
                    displayID: removed.displayID,
                    key: key
                )
            }
        }
        teardown.drainAllRetained()
        if !keys.isEmpty {
            lastDestroyAt = Date()
            DuetooLog.log("Removing all virtual displays (\(keys.count))")
            restoreBuiltInMode()
        }
        // Idle prune so pending entries do not linger until next stream.
        pruneConfirmedTeardowns()
        scheduleTeardownConfirmPoll()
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
        for id in teardown.pendingIDs {
            let cgID = CGDirectDisplayID(id)
            if byID[cgID] == nil, let key = teardown.ledger.key(for: id) {
                byID[cgID] = key
            }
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
                originY: snap.originY,
                widthPoints: snap.widthPoints,
                heightPoints: snap.heightPoints,
                mirrorsDisplayID: CGDisplayMirrorsDisplay(id),
                key: byID[id]
            )
        }
    }

    /// Re-apply arrangement after display reconfiguration (Mirror HW attach +
    /// Extend placement + physical pins). Returns reconcile issues.
    @discardableResult
    func reconcileAfterReconfiguration() -> [DisplayReconcilePolicy.Issue] {
        if ops.deferIfBusy(.reconcile) {
            DuetooLog.log("Reconcile deferred during virtual create")
            return []
        }
        return reconcileAfterReconfigurationNow()
    }

    private func reconcileAfterReconfigurationNow() -> [DisplayReconcilePolicy.Issue] {
        // Arrange may poll mirrors on the RunLoop — hold exclusive (R7 NB1).
        var issues: [DisplayReconcilePolicy.Issue] = []
        withExclusiveWait("reconcile") {
            pruneConfirmedTeardowns()
            let mainID = ActiveDisplayCatalog.mirrorCaptureID()
            let mainBoundsCG = CGDisplayBounds(mainID)
            let mainBounds = DisplayArrangementPolicy.Rect(
                x: Int(mainBoundsCG.origin.x),
                y: Int(mainBoundsCG.origin.y),
                width: Int(mainBoundsCG.size.width),
                height: Int(mainBoundsCG.size.height)
            )
            issues = DisplayReconcilePolicy.issues(
                expected: expectedReconcilePanels,
                live: liveVirtualsForReconcile(),
                pendingTeardownKeys: pendingTeardownKeys,
                pendingTeardownIDs: pendingTeardownIDs,
                sessionPhysicalAnchorMaxX: savedPhysicalAnchorMaxX ?? 0,
                mirrorMainID: mainID,
                mirrorMainBounds: mainBounds
            )
            applyReconcileActions(
                DisplayReconcilePolicy.actions(for: issues),
                issues: issues
            )
        }
        return issues
    }

    /// Run body while holding the exclusive gate so nested create/remove see
    /// busy/defer instead of re-entering mid-wait.
    private func withExclusiveWait(_ tag: String, _ body: () -> Void) {
        if ops.isCreateInProgress {
            // Already inside create/exclusive — body runs inline (same stack).
            body()
            return
        }
        guard ops.beginExclusive() else {
            DuetooLog.log("Exclusive wait skipped (\(tag)) — gate busy")
            body()
            return
        }
        defer {
            let deferred = DisplayPipelineAcquirePolicy
                .deferredOpsSafeAfterCreate(ops.endExclusive())
            runDeferredOperations(deferred)
        }
        body()
    }

    private func runDeferredOperations(
        _ deferred: [VirtualDisplayOperationGate.DeferredOperation]
    ) {
        for op in deferred {
            switch op {
            case .create:
                // Hub retries busy creates — never auto-spawn orphans.
                break
            case .remove(let key):
                removeDisplay(key: key)
            case .removeAll:
                removeAllDisplays()
            case .reconcile:
                _ = reconcileAfterReconfiguration()
            }
        }
    }

    private func pruneConfirmedTeardowns() {
        // Online list — mirror members are inactive and missing from active.
        let online = Set(ActiveDisplayCatalog.onlineDisplayIDs().map { UInt32($0) })
        let confirmed = teardown.prune(onlineDisplayIDs: online)
        guard !confirmed.isEmpty else { return }
        DuetooLog.log(
            "Teardown confirmed gone from System Settings: " +
            confirmed.map(String.init).joined(separator: ",")
        )
    }

    /// Poll until pending teardowns leave the online list (or timeout).
    /// MatePad: confirm often waited for the next create (27–52s).
    private func scheduleTeardownConfirmPoll() {
        let pending = teardown.pendingIDs.count
        guard VirtualDisplayTeardownConfirmPolicy.shouldSchedulePoll(
            pendingCount: pending
        ) else { return }
        let started = Date()
        let delay = VirtualDisplayTeardownConfirmPolicy.nextDelay()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.tickTeardownConfirmPoll(startedAt: started)
        }
    }

    private func tickTeardownConfirmPoll(startedAt: Date) {
        pruneConfirmedTeardowns()
        let elapsed = Date().timeIntervalSince(startedAt)
        let pending = teardown.pendingIDs.count
        guard VirtualDisplayTeardownConfirmPolicy.shouldContinuePolling(
            elapsed: elapsed,
            pendingCount: pending
        ) else { return }
        let delay = VirtualDisplayTeardownConfirmPolicy.nextDelay()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.tickTeardownConfirmPoll(startedAt: startedAt)
        }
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
                teardown.drainPendingRetains()
            case .releaseOrphan(let displayID):
                releaseOrphan(displayID: displayID)
            }
        }
    }

    private func releaseOrphan(displayID: UInt32) {
        if teardown.release(displayID: displayID) {
            DuetooLog.log("Released orphan virtual id=\(displayID)")
        } else {
            teardown.trackOrphan(displayID: displayID)
            DuetooLog.log(
                "Orphan virtual id=\(displayID) has no retained owner — tracked"
            )
        }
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
            DisplaySettle.wait(need - elapsed)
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
        ActiveDisplayCatalog.onlineDisplayIDs().map { id in
            (id: id, name: "Display \(id)")
        }
    }
}
