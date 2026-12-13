import Foundation
import CoreGraphics
import CoreVideo
import ObjectiveC
import DuetooCore

// MARK: - Private API access
// CGVirtualDisplay* are private Objective-C classes in CoreGraphics.

private func allocObject(_ className: String) -> AnyObject? {
    guard let cls = NSClassFromString(className) as? NSObject.Type else { return nil }
    return (cls as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue()
}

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
    }

    private var panels: [String: Panel] = [:]
    private var savedBuiltInID: CGDirectDisplayID?
    private var savedBuiltInMode: CGDisplayMode?
    /// Serials must stay unique across recent destroy/recreate races.
    private var nextSerial: UInt32 = 1
    private var lastDestroyAt: Date?

    deinit {
        removeAllDisplays()
    }

    /// Legacy single-panel API — key `"primary-mirror"`, name `"Duetoo"`.
    func createDisplay(width: Int, height: Int, scale: Int) -> CGDirectDisplayID? {
        createDisplayDetailed(
            key: DisplaySourceID.primaryMirror.raw,
            name: DisplayModePolicy.primaryDisplayName,
            width: width,
            height: height,
            scale: scale
        ).displayID
    }

    /// Creates (or replaces) a named virtual display for a display source key.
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

    /// Same as `createDisplay` but surfaces the underlying private-API failure.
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

        let attempt = { [self] () -> VirtualDisplayCreateResult in
            self.attemptCreate(
                key: key,
                name: name,
                width: width,
                height: height,
                scale: scale
            )
        }
        let first = attempt()
        if first.displayID != nil { return first }
        // WindowServer often returns spawnProxy kr=0x5 if we recreate too soon
        // after destroy; wait and retry once with a fresh serial.
        DuetooLog.log(
            "Virtual display create retry after: \(first.failureReason ?? "unknown")"
        )
        Thread.sleep(forTimeInterval: 0.55)
        return attempt()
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
        guard let descriptor = makeDescriptor(
            name: name,
            pixelsWide: pixelsWide,
            pixelsHigh: pixelsHigh,
            serial: serial
        ) else {
            return .failed("CGVirtualDisplayDescriptor alloc/init failed")
        }
        guard let display = makeDisplay(descriptor: descriptor) else {
            return .failed(
                "CGVirtualDisplay initWithDescriptor failed " +
                "(spawnProxy/WindowServer; often recreate-too-soon after destroy)"
            )
        }
        guard let settings = makeSettings(width: width, height: height, scale: scale) else {
            return .failed("CGVirtualDisplayMode/Settings alloc failed")
        }
        guard applySettings(settings, to: display) else {
            return .failed(
                "applySettings failed for \(width)x\(height) @\(scale)x " +
                "maxPixels=\(pixelsWide)x\(pixelsHigh)"
            )
        }
        guard let idNumber = display.value(forKey: "displayID") as? NSNumber else {
            return .failed("virtual display missing displayID after applySettings")
        }
        let displayID = CGDirectDisplayID(idNumber.uint32Value)
        guard displayID != 0 else {
            return .failed("virtual displayID was 0 after applySettings")
        }
        panels[key] = Panel(virtualDisplay: display, displayID: displayID, name: name)
        separateDisplays()
        Thread.sleep(forTimeInterval: 0.35)
        DuetooLog.log("Virtual display [\(key)] created id=\(displayID)")
        return .ok(displayID)
    }

    private func makeDescriptor(
        name: String,
        pixelsWide: UInt32,
        pixelsHigh: UInt32,
        serial: UInt32
    ) -> NSObject? {
        guard let alloc = allocObject("CGVirtualDisplayDescriptor"),
              let descriptor = (alloc.perform(NSSelectorFromString("init")))?
                .takeUnretainedValue() as? NSObject else {
            DuetooLog.log("Failed to create virtual display descriptor")
            return nil
        }
        descriptor.setValue(name, forKey: "name")
        descriptor.setValue(NSNumber(value: pixelsWide), forKey: "maxPixelsWide")
        descriptor.setValue(NSNumber(value: pixelsHigh), forKey: "maxPixelsHigh")
        descriptor.setValue(
            NSValue(size: NSSize(
                width: Double(pixelsWide) / 220.0 * 25.4,
                height: Double(pixelsHigh) / 220.0 * 25.4
            )),
            forKey: "sizeInMillimeters"
        )
        // Distinct vendor/product from accidental collisions with other tools.
        descriptor.setValue(NSNumber(value: 0x4455), forKey: "productID") // 'DU'
        descriptor.setValue(NSNumber(value: 0x544F), forKey: "vendorID") // 'TO'
        descriptor.setValue(NSNumber(value: serial), forKey: "serialNum")
        descriptor.setValue(DispatchQueue.main, forKey: "queue")
        return descriptor
    }

    private func makeDisplay(descriptor: NSObject) -> NSObject? {
        guard let alloc = allocObject("CGVirtualDisplay"),
              let display = alloc
                .perform(NSSelectorFromString("initWithDescriptor:"), with: descriptor)?
                .takeRetainedValue() as? NSObject else {
            DuetooLog.log("Failed to create virtual display")
            return nil
        }
        return display
    }

    private func makeSettings(width: Int, height: Int, scale: Int) -> NSObject? {
        guard let modeAlloc = allocObject("CGVirtualDisplayMode"),
              let settingsAlloc = allocObject("CGVirtualDisplaySettings"),
              let settings = settingsAlloc.perform(NSSelectorFromString("init"))?
                .takeUnretainedValue() as? NSObject else {
            DuetooLog.log("Failed to create virtual display settings")
            return nil
        }
        typealias ModeInit = @convention(c) (
            AnyObject, Selector, UInt32, UInt32, Double
        ) -> Unmanaged<AnyObject>
        let modeSel = NSSelectorFromString("initWithWidth:height:refreshRate:")
        guard let modeCls = NSClassFromString("CGVirtualDisplayMode"),
              let modeImp = class_getMethodImplementation(modeCls, modeSel) else {
            DuetooLog.log("Failed to find CGVirtualDisplayMode init")
            return nil
        }
        let mode = unsafeBitCast(modeImp, to: ModeInit.self)(
            modeAlloc, modeSel, UInt32(width), UInt32(height), 60.0
        ).takeRetainedValue()
        settings.setValue(NSNumber(value: scale > 1 ? 1 : 0), forKey: "hiDPI")
        settings.setValue([mode], forKey: "modes")
        return settings
    }

    private func applySettings(_ settings: NSObject, to display: NSObject) -> Bool {
        typealias ApplyFn = @convention(c) (AnyObject, Selector, AnyObject) -> ObjCBool
        let applySel = NSSelectorFromString("applySettings:")
        guard let applyImp = class_getMethodImplementation(type(of: display), applySel) else {
            return false
        }
        let ok = unsafeBitCast(applyImp, to: ApplyFn.self)(display, applySel, settings)
        if !ok.boolValue {
            DuetooLog.log("applySettings failed")
        }
        return ok.boolValue
    }

    func removeDisplay(key: String) {
        guard panels.removeValue(forKey: key) != nil else { return }
        lastDestroyAt = Date()
        DuetooLog.log("Removing virtual display [\(key)]")
        if panels.isEmpty {
            restoreBuiltInMode()
        } else {
            separateDisplays()
        }
    }

    /// Removes every Duetoo virtual display and restores built-in mode.
    func removeAllDisplays() {
        let keys = Array(panels.keys)
        for key in keys {
            panels.removeValue(forKey: key)
        }
        if !keys.isEmpty {
            lastDestroyAt = Date()
            DuetooLog.log("Removing all virtual displays (\(keys.count))")
            restoreBuiltInMode()
        }
    }

    /// Legacy — removes all panels (Spec 011 single-display teardown).
    func removeDisplay() {
        removeAllDisplays()
    }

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
        let builtIn = CGMainDisplayID()
        savedBuiltInID = builtIn
        savedBuiltInMode = CGDisplayCopyDisplayMode(builtIn)
        if let mode = savedBuiltInMode {
            DuetooLog.log("Saved built-in \(builtIn) mode \(mode.width)x\(mode.height)")
        }
    }

    private func separateDisplays() {
        guard let builtIn = savedBuiltInID else { return }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return }
        CGConfigureDisplayMirrorOfDisplay(config, builtIn, 0)
        for panel in panels.values {
            CGConfigureDisplayMirrorOfDisplay(config, panel.displayID, 0)
        }
        if let mode = savedBuiltInMode {
            CGConfigureDisplayWithDisplayMode(config, builtIn, mode, nil)
        }
        let result = CGCompleteDisplayConfiguration(config, .forSession)
        DuetooLog.log("Separated displays: \(result.rawValue)")
    }

    private func restoreBuiltInMode() {
        guard let builtIn = savedBuiltInID, let mode = savedBuiltInMode else { return }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return }
        CGConfigureDisplayMirrorOfDisplay(config, builtIn, 0)
        CGConfigureDisplayWithDisplayMode(config, builtIn, mode, nil)
        let result = CGCompleteDisplayConfiguration(config, .permanently)
        DuetooLog.log(
            "Restored built-in mode \(mode.width)x\(mode.height): \(result.rawValue)"
        )
    }
}

extension VirtualDisplayManager {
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
