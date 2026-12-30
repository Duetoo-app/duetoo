import AppKit
import DuetooCore
import SwiftUI

@MainActor
final class IncomingFilePromptViewModel: ObservableObject {
    @Published var deviceLabel: String
    @Published var names: [String]
    @Published var fileCount: Int
    @Published var totalSize: UInt64
    @Published var risky: Bool
    @Published var countdownText: String = ""
    @Published var showDownloadsHint: Bool

    init(
        deviceLabel: String,
        names: [String],
        fileCount: Int,
        totalSize: UInt64,
        risky: Bool,
        showDownloadsHint: Bool
    ) {
        self.deviceLabel = deviceLabel
        self.names = names
        self.fileCount = fileCount
        self.totalSize = totalSize
        self.risky = risky
        self.showDownloadsHint = showDownloadsHint
    }

    func updateCountdown(remainingSeconds: UInt64) {
        countdownText = PairingMenuTitles.panelCountdown(remainingSeconds: remainingSeconds)
    }

    var headline: String {
        if fileCount <= 1, let name = names.first {
            return "\"\(deviceLabel)\" wants to send \(name)"
        }
        return "\"\(deviceLabel)\" wants to send \(fileCount) files"
    }

    var sizeLine: String {
        "\(FileTransferUIFormatting.byteCount(totalSize)) → Downloads/Duetoo"
    }
}

struct IncomingFilePromptView: View {
    @ObservedObject var viewModel: IncomingFilePromptViewModel
    var onDecline: () -> Void
    var onAccept: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                if let mark = BrandAssets.loadMark() {
                    Image(nsImage: mark)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 36, height: 24)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(viewModel.headline)
                        .font(BrandTheme.titleFont())
                        .foregroundStyle(BrandTheme.cream)
                    Text(viewModel.sizeLine)
                        .font(BrandTheme.bodyFont())
                        .foregroundStyle(BrandTheme.cream)
                    if viewModel.risky {
                        Text("This file can run code")
                            .font(BrandTheme.secondaryFont())
                            .foregroundStyle(BrandTheme.sand)
                    }
                    if viewModel.showDownloadsHint {
                        Text(
                            "macOS may ask once for Downloads access so Duetoo can save here."
                        )
                        .font(BrandTheme.secondaryFont())
                        .foregroundStyle(BrandTheme.muted)
                    }
                }
            }

            HStack {
                Text(viewModel.countdownText)
                    .font(BrandTheme.bodyFont())
                    .foregroundStyle(BrandTheme.sand)
                Spacer()
                BrandSecondaryButton(title: "Decline", action: onDecline)
                BrandPrimaryButton(title: "Accept", action: onAccept)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(BrandTheme.ink)
    }
}

/// Non-activating floating Accept/Decline panel for inbound file offers (Spec 021).
final class IncomingFilePromptController: NSWindowController, NSWindowDelegate {
    private let viewModel: IncomingFilePromptViewModel
    private let deadlineNanos: UInt64
    private var countdownTimer: Timer?
    private var resolved = false
    private let onAccept: () -> Void
    private let onDecline: () -> Void

    init(
        deviceLabel: String,
        names: [String],
        fileCount: Int,
        totalSize: UInt64,
        risky: Bool,
        showDownloadsHint: Bool = !UserDefaults.standard.bool(
            forKey: "duetoo.files.downloadsHintShown"
        ),
        timeoutSeconds: UInt64 = 60,
        onAccept: @escaping () -> Void,
        onDecline: @escaping () -> Void
    ) {
        self.deadlineNanos = DispatchTime.now().uptimeNanoseconds
            &+ timeoutSeconds * 1_000_000_000
        self.onAccept = onAccept
        self.onDecline = onDecline
        let vm = IncomingFilePromptViewModel(
            deviceLabel: deviceLabel,
            names: names,
            fileCount: fileCount,
            totalSize: totalSize,
            risky: risky,
            showDownloadsHint: showDownloadsHint
        )
        self.viewModel = vm

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 220),
            styleMask: [.nonactivatingPanel, .titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "Incoming file"
        panel.isReleasedWhenClosed = false
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = NSColor(BrandTheme.ink)
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true

        super.init(window: panel)
        panel.delegate = self

        let root = IncomingFilePromptView(
            viewModel: vm,
            onDecline: { [weak self] in self?.handleDecline() },
            onAccept: { [weak self] in self?.handleAccept() }
        )
        panel.contentView = NSHostingView(rootView: root)
        positionTopRight(panel)
        startCountdown()
        if showDownloadsHint {
            UserDefaults.standard.set(true, forKey: "duetoo.files.downloadsHintShown")
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func markResolved() {
        resolved = true
    }

    private func positionTopRight(_ panel: NSPanel) {
        guard let screen = NSScreen.main else {
            panel.center()
            return
        }
        let frame = screen.visibleFrame
        var origin = frame.origin
        origin.x = frame.maxX - panel.frame.width - 16
        origin.y = frame.maxY - panel.frame.height - 16
        panel.setFrameOrigin(origin)
    }

    private func handleAccept() {
        resolved = true
        onAccept()
        close()
    }

    private func handleDecline() {
        resolved = true
        onDecline()
        close()
    }

    func windowWillClose(_ notification: Notification) {
        countdownTimer?.invalidate()
        if !resolved {
            onDecline()
        }
    }

    private func startCountdown() {
        refreshCountdown()
        countdownTimer?.invalidate()
        countdownTimer = CommonModeTimer.scheduleRepeating(every: 1) { [weak self] _ in
            Task { @MainActor in self?.refreshCountdown() }
        }
    }

    @MainActor
    private func refreshCountdown() {
        let now = DispatchTime.now().uptimeNanoseconds
        if now >= deadlineNanos {
            viewModel.updateCountdown(remainingSeconds: 0)
            resolved = true
            countdownTimer?.invalidate()
            onDecline()
            close()
            return
        }
        let seconds = (deadlineNanos &- now) / 1_000_000_000
        viewModel.updateCountdown(remainingSeconds: seconds)
    }
}

enum FileTransferUIFormatting {
    static func byteCount(_ bytes: UInt64) -> String {
        if bytes >= 1_000_000_000 {
            return String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
        }
        if bytes >= 1_000_000 {
            return String(format: "%.1f MB", Double(bytes) / 1_000_000)
        }
        if bytes >= 1_000 {
            return String(format: "%.0f KB", Double(bytes) / 1_000)
        }
        return "\(bytes) B"
    }
}
