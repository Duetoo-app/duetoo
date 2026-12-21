import CoreGraphics
import Foundation
import ObjectiveC

enum VirtualDisplayFactory {
    static func allocObject(_ className: String) -> AnyObject? {
        guard let cls = NSClassFromString(className) as? NSObject.Type else {
            return nil
        }
        // alloc returns +1; pair with takeRetainedValue on the matching init.
        return (cls as AnyObject)
            .perform(NSSelectorFromString("alloc"))?
            .takeUnretainedValue()
    }

    static func makeDescriptor(
        name: String,
        pixelsWide: UInt32,
        pixelsHigh: UInt32,
        serial: UInt32
    ) -> NSObject? {
        guard let alloc = allocObject("CGVirtualDisplayDescriptor"),
              // Claim the alloc +1 (was takeUnretained → leak; Bean Round 5).
              let descriptor = (alloc.perform(NSSelectorFromString("init")))?
                .takeRetainedValue() as? NSObject else {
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
        descriptor.setValue(NSNumber(value: 0x4455), forKey: "productID")
        descriptor.setValue(NSNumber(value: 0x544F), forKey: "vendorID")
        descriptor.setValue(NSNumber(value: serial), forKey: "serialNum")
        descriptor.setValue(DispatchQueue.main, forKey: "queue")
        return descriptor
    }

    static func makeDisplay(descriptor: NSObject) -> NSObject? {
        guard let alloc = allocObject("CGVirtualDisplay"),
              let display = alloc
                .perform(NSSelectorFromString("initWithDescriptor:"), with: descriptor)?
                .takeRetainedValue() as? NSObject else {
            return nil
        }
        return display
    }

    static func makeSettings(width: Int, height: Int, scale: Int) -> NSObject? {
        guard let modeAlloc = allocObject("CGVirtualDisplayMode"),
              let settingsAlloc = allocObject("CGVirtualDisplaySettings"),
              let settings = settingsAlloc.perform(NSSelectorFromString("init"))?
                .takeRetainedValue() as? NSObject else {
            return nil
        }
        typealias ModeInit = @convention(c) (
            AnyObject, Selector, UInt32, UInt32, Double
        ) -> Unmanaged<AnyObject>
        let modeSel = NSSelectorFromString("initWithWidth:height:refreshRate:")
        guard let modeCls = NSClassFromString("CGVirtualDisplayMode"),
              let modeImp = class_getMethodImplementation(modeCls, modeSel) else {
            return nil
        }
        let mode = unsafeBitCast(modeImp, to: ModeInit.self)(
            modeAlloc, modeSel, UInt32(width), UInt32(height), 60.0
        ).takeRetainedValue()
        settings.setValue(NSNumber(value: scale > 1 ? 1 : 0), forKey: "hiDPI")
        settings.setValue([mode], forKey: "modes")
        return settings
    }

    static func applySettings(_ settings: NSObject, to display: NSObject) -> Bool {
        typealias ApplyFn = @convention(c) (AnyObject, Selector, AnyObject) -> ObjCBool
        let applySel = NSSelectorFromString("applySettings:")
        guard let applyImp = class_getMethodImplementation(
            type(of: display),
            applySel
        ) else {
            return false
        }
        return unsafeBitCast(applyImp, to: ApplyFn.self)(
            display,
            applySel,
            settings
        ).boolValue
    }
}
