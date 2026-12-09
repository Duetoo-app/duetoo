import Foundation
import CoreGraphics
import CoreVideo

// MARK: - Private API access
// CGVirtualDisplay* are private Objective-C classes in CoreGraphics (the ones used by
// DeskPad / BetterDisplay). They are not C functions, so they are driven through the
// Objective-C runtime (KVC + IMP casts) instead of linking against missing symbols.

import ObjectiveC

private func allocObject(_ className: String) -> AnyObject? {
    guard let cls = NSClassFromString(className) as? NSObject.Type else { return nil }
    return (cls as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue()
}

class VirtualDisplayManager {
    private var virtualDisplay: AnyObject?
    private var currentDisplayID: CGDirectDisplayID?
    private var savedBuiltInID: CGDirectDisplayID?
    private var savedBuiltInMode: CGDisplayMode?
    
    deinit {
        removeDisplay()
    }
    
    /// Creates a virtual display with the specified dimensions
    /// - Parameters:
    ///   - width: Logical width in points
    ///   - height: Logical height in points
    ///   - scale: Retina scale factor (1 for normal, 2 for HiDPI)
    /// - Returns: The CGDirectDisplayID if successful, nil otherwise
    func createDisplay(width: Int, height: Int, scale: Int) -> CGDirectDisplayID? {
        removeDisplay()
        rememberBuiltInMode()
        
        let pixelsWide = UInt32(width * scale)
        let pixelsHigh = UInt32(height * scale)
        
        print("Creating virtual display: \(width)x\(height) @ \(scale)x (\(pixelsWide)x\(pixelsHigh) pixels)")
        
        // Descriptor
        guard let descriptorAlloc = allocObject("CGVirtualDisplayDescriptor"),
              let descriptor = (descriptorAlloc.perform(NSSelectorFromString("init")))?.takeUnretainedValue() as? NSObject else {
            print("Failed to create virtual display descriptor (private API unavailable)")
            return nil
        }
        descriptor.setValue("Duetoo", forKey: "name")
        descriptor.setValue(NSNumber(value: pixelsWide), forKey: "maxPixelsWide")
        descriptor.setValue(NSNumber(value: pixelsHigh), forKey: "maxPixelsHigh")
        // ~220 DPI physical size
        descriptor.setValue(NSValue(size: NSSize(width: Double(pixelsWide) / 220.0 * 25.4,
                                                 height: Double(pixelsHigh) / 220.0 * 25.4)),
                            forKey: "sizeInMillimeters")
        descriptor.setValue(NSNumber(value: 0x4D4C), forKey: "productID")
        descriptor.setValue(NSNumber(value: 0x4D4C), forKey: "vendorID")
        descriptor.setValue(NSNumber(value: 1), forKey: "serialNum")
        descriptor.setValue(DispatchQueue.main, forKey: "queue")
        
        // Display
        // `alloc` returns +1. `initWithDescriptor:` consumes it and returns +1.
        // takeRetainedValue hands that retain to ARC so releasing `virtualDisplay`
        // actually destroys the panel. takeUnretainedValue leaked it until quit.
        guard let displayAlloc = allocObject("CGVirtualDisplay"),
              let display = displayAlloc.perform(NSSelectorFromString("initWithDescriptor:"), with: descriptor)?.takeRetainedValue() as? NSObject else {
            print("Failed to create virtual display")
            return nil
        }
        
        // Settings with one mode (logical size, 60 Hz)
        guard let modeAlloc = allocObject("CGVirtualDisplayMode"),
              let settingsAlloc = allocObject("CGVirtualDisplaySettings"),
              let settings = settingsAlloc.perform(NSSelectorFromString("init"))?.takeUnretainedValue() as? NSObject else {
            print("Failed to create virtual display settings")
            return nil
        }
        typealias ModeInit = @convention(c) (AnyObject, Selector, UInt32, UInt32, Double) -> Unmanaged<AnyObject>
        let modeSel = NSSelectorFromString("initWithWidth:height:refreshRate:")
        guard let modeCls = NSClassFromString("CGVirtualDisplayMode"),
              let modeImp = class_getMethodImplementation(modeCls, modeSel) else {
            print("Failed to find CGVirtualDisplayMode init")
            return nil
        }
        let mode = unsafeBitCast(modeImp, to: ModeInit.self)(modeAlloc, modeSel, UInt32(width), UInt32(height), 60.0).takeRetainedValue()
        settings.setValue(NSNumber(value: scale > 1 ? 1 : 0), forKey: "hiDPI")
        settings.setValue([mode], forKey: "modes")
        
        typealias ApplyFn = @convention(c) (AnyObject, Selector, AnyObject) -> ObjCBool
        let applySel = NSSelectorFromString("applySettings:")
        if let applyImp = class_getMethodImplementation(type(of: display), applySel) {
            let ok = unsafeBitCast(applyImp, to: ApplyFn.self)(display, applySel, settings)
            if !ok.boolValue {
                print("applySettings failed")
                return nil
            }
        }
        
        guard let idNumber = display.value(forKey: "displayID") as? NSNumber else {
            print("Virtual display has no displayID")
            return nil
        }
        let displayID = CGDirectDisplayID(idNumber.uint32Value)
        virtualDisplay = display
        currentDisplayID = displayID
        
        DuetooLog.log("Virtual display created with ID: \(displayID)")
        separateDisplays(virtualID: displayID)
        
        // Give the system time to register the display
        Thread.sleep(forTimeInterval: 0.5)
        
        return displayID
    }
    
    /// Removes the current virtual display and puts the built-in panel
    /// back on the mode it had before streaming.
    func removeDisplay() {
        let hadDisplay = virtualDisplay != nil
        virtualDisplay = nil
        currentDisplayID = nil
        guard hadDisplay else { return }
        DuetooLog.log("Removing virtual display")
        restoreBuiltInMode()
    }
    
    private func rememberBuiltInMode() {
        let builtIn = CGMainDisplayID()
        savedBuiltInID = builtIn
        savedBuiltInMode = CGDisplayCopyDisplayMode(builtIn)
        if let mode = savedBuiltInMode {
            DuetooLog.log("Saved built-in \(builtIn) mode \(mode.width)x\(mode.height)")
        }
    }
    
    private func separateDisplays(virtualID: CGDirectDisplayID) {
        guard let builtIn = savedBuiltInID else { return }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return }
        // Keep the laptop panel as its own display. A mirrored set makes
        // macOS drop the built-in panel to the virtual display's mode.
        CGConfigureDisplayMirrorOfDisplay(config, builtIn, 0)
        CGConfigureDisplayMirrorOfDisplay(config, virtualID, 0)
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
        DuetooLog.log("Restored built-in mode \(mode.width)x\(mode.height): \(result.rawValue)")
    }
    
    /// Gets the current display ID
    var displayID: CGDirectDisplayID? {
        return currentDisplayID
    }
}

// MARK: - Fallback Implementation
// If CGVirtualDisplay doesn't work, provide fallback using CGDisplayStream
// This won't create a new display but can mirror an existing one

extension VirtualDisplayManager {
    /// Lists all available displays for fallback mode
    static func availableDisplays() -> [(id: CGDirectDisplayID, name: String)] {
        var displays: [CGDirectDisplayID] = Array(
            repeating: 0,
            count: 16
        )
        var displayCount: UInt32 = 0
        
        let result = CGGetActiveDisplayList(
            UInt32(displays.count),
            &displays,
            &displayCount
        )
        
        guard result == .success else { return [] }
        
        return displays.prefix(Int(displayCount)).map { displayID in
            let name = getDisplayName(displayID) ?? "Display \(displayID)"
            return (id: displayID, name: name)
        }
    }
    
    private static func getDisplayName(_ displayID: CGDirectDisplayID) -> String? {
        guard let info = CoreDisplay_DisplayCreateInfoDictionary(displayID)?.takeRetainedValue() as? [String: Any] else {
            return nil
        }
        
        if let names = info["DisplayProductName"] as? [String: String],
           let name = names["en_US"] ?? names.values.first {
            return name
        }
        
        return nil
    }
}

// CoreDisplay framework function
@_silgen_name("CoreDisplay_DisplayCreateInfoDictionary")
func CoreDisplay_DisplayCreateInfoDictionary(
    _ display: CGDirectDisplayID
) -> Unmanaged<CFDictionary>?
