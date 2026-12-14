import Foundation
import CoreGraphics
import CoreVideo
import DuetooCore

/// Outcome of creating a Duetoo virtual display panel.
struct VirtualDisplayCreateResult: Equatable {
    var displayID: CGDirectDisplayID?
    var failureReason: String?

    static func ok(_ id: CGDirectDisplayID) -> VirtualDisplayCreateResult {
        VirtualDisplayCreateResult(displayID: id, failureReason: nil)
    }

    static func failed(_ reason: String) -> VirtualDisplayCreateResult {
        VirtualDisplayCreateResult(displayID: nil, failureReason: reason)
    }
}

/// Manages one or more concurrent Duetoo virtual displays (Spec 014).
class VirtualDisplayManager {
    private struct Panel {
        var virtualDisplay: AnyObject
        var displayID: CGDirectDisplayID
        var name: String
        var logicalWidth: Int
        var logicalHeight: Int
    }

    private var panels: [String: Panel] = [:]
    private var savedBuiltInID: CGDirectDisplayID?
    private var savedBuiltInMode: CGDisplayMode?
    private var savedBuiltInOriginX: Int32?
    private var savedBuiltInOriginY: Int32?
    /// Physical desktop maxX before any Duetoo virtual — used for all places.
    private var savedPhysicalAnchorMaxX: Int?
    private var nextSerial: UInt32 = 1
    private var lastDestroyAt: Date?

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
        panels[key] = Panel(
            virtualDisplay: display,
            displayID: displayID,
            name: name,
            logicalWidth: width,
            logicalHeight: height
        )
        // Always re-lay every panel from the session physical anchor so a new
        // Extend cannot wedge into an HDMI/builtin gap left by a prior place.
        guard arrangeAsIndependentPanels(forceReplace: true) else {
            panels.removeValue(forKey: key)
            lastDestroyAt = Date()
            if !panels.isEmpty {
                _ = arrangeAsIndependentPanels(forceReplace: true)
            }
            return .failed(DisplayArrangementPolicy.hardwareMirrorFailureReason)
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
        guard panels.removeValue(forKey: key) != nil else { return }
        lastDestroyAt = Date()
        DuetooLog.log("Removing virtual display [\(key)]")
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
        for key in keys { panels.removeValue(forKey: key) }
        if !keys.isEmpty {
            lastDestroyAt = Date()
            DuetooLog.log("Removing all virtual displays (\(keys.count))")
            restoreBuiltInMode()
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
            Thread.sleep(forTimeInterval: need - elapsed)
        }
    }

    private func rememberBuiltInMode() {
        ActiveDisplayCatalog.logInventory("remember-builtin")
        // Prefer the true laptop panel — never confuse HDMI-as-main with built-in.
        let builtIn = ActiveDisplayCatalog.builtinID() ?? CGMainDisplayID()
        savedBuiltInID = builtIn
        savedBuiltInMode = CGDisplayCopyDisplayMode(builtIn)
        let bounds = CGDisplayBounds(builtIn)
        savedBuiltInOriginX = Int32(bounds.origin.x)
        savedBuiltInOriginY = Int32(bounds.origin.y)
        // Freeze physical anchor once — live maxX grows when OS shoves the laptop.
        let anchor = ActiveDisplayCatalog.physicalDesktopMaxX()
        savedPhysicalAnchorMaxX = anchor
        if let mode = savedBuiltInMode {
            let kind = CGDisplayIsBuiltin(builtIn) != 0 ? "builtin" : "fallback-main"
            DuetooLog.log(
                "Saved \(kind) \(builtIn) mode \(mode.width)x\(mode.height) " +
                "origin=(\(savedBuiltInOriginX!),\(savedBuiltInOriginY!)) " +
                "sessionPhysicalAnchor=\(anchor)"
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
                logicalHeight: panel.logicalHeight
            )
        }
        return VirtualDisplayArranger.arrange(
            builtIn: builtIn,
            builtInMode: savedBuiltInMode,
            builtInOriginX: savedBuiltInOriginX,
            builtInOriginY: savedBuiltInOriginY,
            panels: refs,
            sessionPhysicalAnchorMaxX: anchor,
            forceReplace: forceReplace,
            log: { DuetooLog.log($0) }
        )
    }

    private func restoreBuiltInMode() {
        defer {
            savedPhysicalAnchorMaxX = nil
            savedBuiltInOriginX = nil
            savedBuiltInOriginY = nil
        }
        guard let builtIn = savedBuiltInID, let mode = savedBuiltInMode else { return }
        // Only restore the laptop panel — do not touch HDMI arrangement/mode.
        guard CGDisplayIsBuiltin(builtIn) != 0 else {
            DuetooLog.log(
                "Skip restore — saved id \(builtIn) is not built-in (HDMI desk)"
            )
            return
        }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return }
        CGConfigureDisplayMirrorOfDisplay(config, builtIn, 0)
        if let ox = savedBuiltInOriginX, let oy = savedBuiltInOriginY {
            CGConfigureDisplayOrigin(config, builtIn, ox, oy)
        }
        CGConfigureDisplayWithDisplayMode(config, builtIn, mode, nil)
        let result = CGCompleteDisplayConfiguration(config, .permanently)
        DuetooLog.log(
            "Restored built-in mode \(mode.width)x\(mode.height): \(result.rawValue)"
        )
        ActiveDisplayCatalog.logInventory("after-restore")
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
