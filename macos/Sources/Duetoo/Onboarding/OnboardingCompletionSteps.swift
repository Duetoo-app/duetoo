import DuetooCore
import SwiftUI

// MARK: - Step 3: Guided Pairing

struct OnboardingPairingStep: View {
    @Binding var pairingMode: OnboardingPairingMode
    let pairedDeviceName: String?
    let onOpenPairingPanel: () -> Void

    var body: some View {
        HStack(spacing: 36) {
            VStack(alignment: .leading, spacing: 14) {
                Text("PAIR YOUR FIRST DEVICE")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(BrandTheme.copper)

                Text("Connect in seconds.")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(BrandTheme.cream)

                Text(
                    "Open Duetoo on your Android tablet or phone (works on " +
                    "Samsung, Xiaomi, Lenovo, and Huawei without Google Services)."
                )
                .font(.system(size: 13.5))
                .foregroundStyle(BrandTheme.muted)
                .lineSpacing(3)

                pairingModePicker

                VStack(alignment: .leading, spacing: 8) {
                    if pairingMode == .wifi {
                        stepRow("1", "Make sure both devices are on the same Wi-Fi.")
                        stepRow("2", "Click Start Pairing to display a local QR code or 6-digit code.")
                        stepRow("3", "Scan from your Android device — encrypted locally, no account.")
                    } else {
                        stepRow("1", "Plug your Android tablet into your Mac with a USB-C cable.")
                        stepRow("2", "Enable USB Debugging once on Android for ultra-low latency.")
                        stepRow("3", "Open Duetoo on Android — it connects automatically over USB.")
                    }
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            pairingActionCard
                .frame(width: 280)
        }
    }

    private var pairingModePicker: some View {
        HStack(spacing: 4) {
            ForEach(OnboardingPairingMode.allCases, id: \.rawValue) { mode in
                let selected = pairingMode == mode
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        pairingMode = mode
                    }
                } label: {
                    Text(mode.label)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? BrandTheme.onCopper : BrandTheme.cream)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9)
                                .fill(selected ? BrandTheme.copper : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 12).fill(BrandTheme.cardSurface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(BrandTheme.hairline, lineWidth: 1))
    }

    private func stepRow(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(BrandTheme.copper)
                .frame(width: 20, height: 20)
                .background(Circle().fill(BrandTheme.copper.opacity(0.16)))
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(BrandTheme.cream.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var pairingActionCard: some View {
        VStack(spacing: 16) {
            if let deviceName = pairedDeviceName {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(BrandTheme.emerald)
                Text("Connected!")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(BrandTheme.cream)
                Text(deviceName)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(BrandTheme.emerald)
            } else {
                Image(systemName: pairingMode == .wifi ? "qrcode" : "cable.connector")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(BrandTheme.copper)

                Text(
                    pairingMode == .wifi
                        ? "Ready to pair over Wi-Fi"
                        : "Ready for USB-C"
                )
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)

                Button {
                    onOpenPairingPanel()
                } label: {
                    Text("Start Pairing (QR / Code)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(BrandTheme.onCopper)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(BrandTheme.warmCopperGradient))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 18).fill(BrandTheme.cardSurface))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(
                    pairedDeviceName != nil ? BrandTheme.emerald : BrandTheme.hairlineStrong,
                    lineWidth: 1.2
                )
        )
    }
}

// MARK: - Step 4: Superpowers

struct OnboardingSuperpowersStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("MORE THAN A SECOND SCREEN")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(BrandTheme.copper)
                Text("Everything your Mac & Android can now do together.")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(BrandTheme.cream)
            }

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)],
                spacing: 14
            ) {
                powerCard(
                    icon: "display.2",
                    title: "True Extended Display",
                    detail: "Expand your macOS desktop onto your Android tablet over Wi-Fi or USB-C."
                )
                powerCard(
                    icon: "iphone.and.arrow.forward",
                    title: "Reverse Cast & Control",
                    detail: "View and control your Android screen in a floating Mac window."
                )
                powerCard(
                    icon: "arrow.up.arrow.down.circle",
                    title: "File Drop & Shared Clipboard",
                    detail: "Drag files and copy-paste text across devices directly over local LAN."
                )
                powerCard(
                    icon: "cursorarrow.motionlines",
                    title: "Shared Keyboard & Mouse",
                    detail: "Glide your Mac cursor right onto your tablet and type seamlessly."
                )
            }

            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(BrandTheme.emerald)
                Text("100% Local · End-to-End Encrypted · Zero Cloud Accounts")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(BrandTheme.muted)
            }
            .padding(.top, 2)
        }
    }

    private func powerCard(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(BrandTheme.copper)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10).fill(BrandTheme.copper.opacity(0.14)))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(BrandTheme.muted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(BrandTheme.cardSurface))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(BrandTheme.hairline, lineWidth: 1))
    }
}

// MARK: - Step 5: Ready

struct OnboardingReadyStep: View {
    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(BrandTheme.emerald.opacity(0.15))
                    .frame(width: 72, height: 72)
                Image(systemName: "sparkles")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(BrandTheme.copper)
            }

            VStack(spacing: 8) {
                Text("You’re all set.")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(BrandTheme.cream)
                Text(
                    "Duetoo lives quietly in your macOS Menu Bar. " +
                    "Click its icon anytime or press ⌘O to open Control Center."
                )
                .font(.system(size: 14.5))
                .foregroundStyle(BrandTheme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
            }

            menuBarHintPill
        }
    }

    private var menuBarHintPill: some View {
        HStack(spacing: 12) {
            Text("Menu Bar")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(BrandTheme.muted)
            Image(systemName: "arrow.right")
                .font(.system(size: 11))
                .foregroundStyle(BrandTheme.muted)
            HStack(spacing: 6) {
                if let mark = BrandAssets.loadMark() {
                    Image(nsImage: mark)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                }
                Text("Duetoo")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(BrandTheme.copper.opacity(0.22)))
            .overlay(Capsule().stroke(BrandTheme.copper.opacity(0.6), lineWidth: 1))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(BrandTheme.cardSurface))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(BrandTheme.hairline, lineWidth: 1))
    }
}
