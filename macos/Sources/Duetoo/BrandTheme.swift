import AppKit
import SwiftUI

/// Spec 012 Rev 2 brand tokens (aligned with Android `colors.xml`).
enum BrandTheme {
    static let ink = Color(hex: 0x101114)
    static let cardSurface = Color(hex: 0x17191E)
    static let canvasSurface = Color(hex: 0x131519)
    static let inkRaised = Color(hex: 0x1C1F27)
    static let inkLine = Color(hex: 0x343846)
    static let hairline = Color.white.opacity(0.08)
    static let hairlineStrong = Color.white.opacity(0.14)
    static let cream = Color(hex: 0xF4F1EA)
    static let muted = Color(hex: 0xA8A59C)
    static let copper = Color(hex: 0xE7A15A)
    static let onCopper = Color(hex: 0x1A1208)
    static let bronze = Color(hex: 0xD4843E)
    static let sand = Color(hex: 0xF0C88C)
    static let emerald = Color(hex: 0x34D399)

    static let copperGradient = LinearGradient(
        colors: [cream, copper],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let warmCopperGradient = LinearGradient(
        colors: [Color(hex: 0xF0C88C), Color(hex: 0xD4843E)],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let sidebarActiveFill = LinearGradient(
        colors: [
            Color(hex: 0xE7A15A).opacity(0.28),
            Color(hex: 0xD4843E).opacity(0.14)
        ],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let cardRadius: CGFloat = 18
    static let controlRadius: CGFloat = 16
    static let panelRadius: CGFloat = 20
    static let pillRadius: CGFloat = 999

    static func titleFont() -> Font { .system(size: 20, weight: .semibold) }
    static func bodyFont() -> Font { .system(size: 14) }
    static func secondaryFont() -> Font { .system(size: 12) }
    static func otpDigitFont() -> Font {
        .system(size: 28, weight: .medium, design: .monospaced)
    }
}

enum BrandAssets {
    /// Full-color Duetoo lockup (`mark + wordmark` with interlocking `oo`),
    /// rendered straight from `brand/source/static-lockup-transparent.svg`.
    static func loadLockup() -> NSImage? {
        loadBundledImage(baseName: "BrandLockup")
    }

    /// Full-color Duetoo mark-only, rendered straight from `brand/derived/mark-only.svg`.
    static func loadMark() -> NSImage? {
        if let image = loadBundledImage(baseName: "BrandMark") {
            return image
        }
        if let image = HostSupport.loadMenuBarTemplate() {
            return image
        }
        if let image = NSImage(named: "AppIcon") {
            return image
        }
        let repoIcon = Bundle.main.url(
            forResource: "AppIcon",
            withExtension: "icns",
            subdirectory: nil
        )
        if let repoIcon, let image = NSImage(contentsOf: repoIcon) {
            return image
        }
        return nil
    }

    private static func loadBundledImage(baseName: String) -> NSImage? {
        let candidates = ["\(baseName)@2x", baseName]
        #if SWIFT_PACKAGE
        for name in candidates {
            if let url = Bundle.module.url(forResource: name, withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                return image
            }
        }
        #endif
        for name in candidates {
            if let url = Bundle.main.url(forResource: name, withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                return image
            }
        }
        if let image = NSImage(named: baseName) {
            return image
        }
        return nil
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        let red = Double((hex >> 16) & 0xFF) / 255
        let green = Double((hex >> 8) & 0xFF) / 255
        let blue = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

enum PairingDigitNormalizer {
    static func normalize(_ raw: String) -> String {
        var out = ""
        for scalar in raw.unicodeScalars {
            let digit: UInt32?
            switch scalar.value {
            case 0x30...0x39:
                digit = scalar.value
            case 0x0660...0x0669:
                digit = scalar.value - 0x0660 + 0x30
            case 0x06F0...0x06F9:
                digit = scalar.value - 0x06F0 + 0x30
            default:
                digit = nil
            }
            if let digit, let scalar = UnicodeScalar(digit) {
                out.append(Character(scalar))
            }
        }
        return String(out.prefix(6))
    }

    static func displayGroups(from digits: String) -> (String, String) {
        let normalized = normalize(digits)
        let padded = normalized.padding(
            toLength: 6,
            withPad: " ",
            startingAt: 0
        )
        let left = String(padded.prefix(3))
        let right = String(padded.suffix(3))
        return (left, right)
    }
}

struct BrandPrimaryButton: View {
    let title: String
    let action: () -> Void
    @State private var pressed = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(BrandTheme.bodyFont().weight(.semibold))
                .foregroundStyle(BrandTheme.onCopper)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(pressed ? BrandTheme.bronze : BrandTheme.copper)
                .clipShape(RoundedRectangle(cornerRadius: BrandTheme.controlRadius))
        }
        .buttonStyle(.plain)
        .onLongPressGesture(minimumDuration: 0, pressing: { pressed = $0 }, perform: {})
        .keyboardShortcut(.defaultAction)
    }
}

struct BrandSecondaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(BrandTheme.bodyFont())
                .foregroundStyle(BrandTheme.copper)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .overlay(
                    RoundedRectangle(cornerRadius: BrandTheme.controlRadius)
                        .stroke(BrandTheme.inkLine, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

enum PairingQRImage {
    static func make(from string: String, size: CGFloat = 240) -> NSImage? {
        let data = string.data(using: .utf8)
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("H", forKey: "inputCorrectionLevel")
        guard let ciImage = filter.outputImage else { return nil }
        let extent = ciImage.extent
        let scale = size / extent.width
        let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: NSSize(width: size, height: size))
        image.addRepresentation(rep)
        return image
    }
}
