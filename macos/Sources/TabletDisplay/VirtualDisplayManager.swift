import Foundation
import CoreGraphics
import CoreVideo

// MARK: - Private API Declarations
// These are private APIs used by tools like BetterDisplay
// CGVirtualDisplay is undocumented but functional on macOS 14+

typealias CGVirtualDisplayDescriptor = UnsafeMutableRawPointer
typealias CGVirtualDisplay = UnsafeMutableRawPointer

@_silgen_name("CGVirtualDisplayDescriptorCreate")
func CGVirtualDisplayDescriptorCreate(
    _ width: UInt32,
    _ height: UInt32,
    _ pixelsWide: UInt32,
    _ pixelsHigh: UInt32
) -> CGVirtualDisplayDescriptor?

@_silgen_name("CGVirtualDisplayCreate")
func CGVirtualDisplayCreate(
    _ descriptor: CGVirtualDisplayDescriptor
) -> CGVirtualDisplay?

@_silgen_name("CGVirtualDisplayGetDisplayID")
func CGVirtualDisplayGetDisplayID(
    _ virtualDisplay: CGVirtualDisplay
) -> CGDirectDisplayID

@_silgen_name("CGVirtualDisplayDestroy")
func CGVirtualDisplayDestroy(
    _ virtualDisplay: CGVirtualDisplay
) -> Void

class VirtualDisplayManager {
    private var virtualDisplay: CGVirtualDisplay?
    private var currentDisplayID: CGDirectDisplayID?
    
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
        // Remove existing display if any
        removeDisplay()
        
        let w = UInt32(width)
        let h = UInt32(height)
        let pixelsWide = UInt32(width * scale)
        let pixelsHigh = UInt32(height * scale)
        
        print("Creating virtual display: \(width)x\(height) @ \(scale)x (\(pixelsWide)x\(pixelsHigh) pixels)")
        
        // Create descriptor
        guard let descriptor = CGVirtualDisplayDescriptorCreate(w, h, pixelsWide, pixelsHigh) else {
            print("Failed to create virtual display descriptor")
            return nil
        }
        
        // Create virtual display
        guard let display = CGVirtualDisplayCreate(descriptor) else {
            print("Failed to create virtual display")
            return nil
        }
        
        virtualDisplay = display
        
        // Get display ID
        let displayID = CGVirtualDisplayGetDisplayID(display)
        currentDisplayID = displayID
        
        print("Virtual display created with ID: \(displayID)")
        
        // Give the system time to register the display
        Thread.sleep(forTimeInterval: 0.5)
        
        return displayID
    }
    
    /// Removes the current virtual display
    func removeDisplay() {
        guard let display = virtualDisplay else { return }
        
        print("Removing virtual display")
        CGVirtualDisplayDestroy(display)
        
        virtualDisplay = nil
        currentDisplayID = nil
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
