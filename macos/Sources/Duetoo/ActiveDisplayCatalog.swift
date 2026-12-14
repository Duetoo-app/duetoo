import CoreGraphics
import DuetooCore
import Foundation

/// Live CG display inventory classified by `DisplayIdentityPolicy`.
enum ActiveDisplayCatalog {
    static func snapshots() -> [DisplayIdentityPolicy.Snapshot] {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        CGGetActiveDisplayList(16, &ids, &count)
        var out: [DisplayIdentityPolicy.Snapshot] = []
        for index in 0..<Int(count) {
            let id = ids[index]
            let bounds = CGDisplayBounds(id)
            out.append(
                DisplayIdentityPolicy.Snapshot(
                    id: id,
                    isMain: CGDisplayIsMain(id) != 0,
                    isBuiltin: CGDisplayIsBuiltin(id) != 0,
                    vendorID: CGDisplayVendorNumber(id),
                    productID: CGDisplayModelNumber(id),
                    serial: CGDisplaySerialNumber(id),
                    originX: Int(bounds.origin.x),
                    originY: Int(bounds.origin.y),
                    widthPoints: Int(bounds.size.width),
                    heightPoints: Int(bounds.size.height)
                )
            )
        }
        return out
    }

    static func logInventory(_ tag: String) {
        let snaps = snapshots()
        DuetooLog.log("Displays[\(tag)] count=\(snaps.count)")
        for snap in snaps {
            DuetooLog.log(
                "  id=\(snap.id) role=\(snap.role.rawValue) main=\(snap.isMain) " +
                String(
                    format: "vendor=0x%04x product=0x%04x serial=%u ",
                    snap.vendorID,
                    snap.productID,
                    snap.serial
                ) +
                "bounds=(\(snap.originX),\(snap.originY) " +
                "\(snap.widthPoints)x\(snap.heightPoints))"
            )
        }
    }

    static func builtinID() -> CGDirectDisplayID? {
        DisplayIdentityPolicy.builtinDisplay(snapshots()).map {
            CGDirectDisplayID($0.id)
        }
    }

    static func mirrorCaptureID() -> CGDirectDisplayID {
        if let id = DisplayIdentityPolicy.mirrorCaptureDisplayID(snapshots()) {
            return CGDirectDisplayID(id)
        }
        return CGMainDisplayID()
    }

    static func physicalDesktopMaxX() -> Int {
        DisplayIdentityPolicy.physicalDesktopMaxX(snapshots())
    }

    static func duetooVirtualIDs() -> [CGDirectDisplayID] {
        DisplayIdentityPolicy.duetooVirtualDisplays(snapshots()).map {
            CGDirectDisplayID($0.id)
        }
    }
}
