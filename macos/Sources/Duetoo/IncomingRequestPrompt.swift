import AppKit
import DuetooCore
import SwiftUI

@MainActor
final class IncomingRequestPromptViewModel: ObservableObject {
    @Published var snapshot: IncomingPromptSnapshot
    @Published var countdownText: String = ""
    @Published var incomingPaused: Bool

    init(snapshot: IncomingPromptSnapshot, incomingPaused: Bool) {
        self.snapshot = snapshot
        self.incomingPaused = incomingPaused
    }

    func updateCountdown(remainingSeconds: UInt64) {
        countdownText = PairingMenuTitles.panelCountdown(remainingSeconds: remainingSeconds)
    }
}

struct IncomingRequestPromptView: View {
    @ObservedObject var viewModel: IncomingRequestPromptViewModel
    var onPauseToggle: () -> Void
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
                    Text("\"\(viewModel.snapshot.name)\" wants to connect")
                        .font(BrandTheme.titleFont())
                        .foregroundStyle(BrandTheme.cream)
                    Text(
                        "\(viewModel.snapshot.address) · " +
                        viewModel.snapshot.transport.label
                    )
                    .font(BrandTheme.bodyFont())
                    .foregroundStyle(BrandTheme.cream)
                    Text("name claimed by the device")
                        .font(BrandTheme.secondaryFont())
                        .foregroundStyle(BrandTheme.muted)
                }
            }

            HStack {
                Text(viewModel.countdownText)
                    .font(BrandTheme.bodyFont())
                    .foregroundStyle(BrandTheme.sand)
                Spacer()
                if viewModel.snapshot.queuedCount > 0 {
                    Text("+\(viewModel.snapshot.queuedCount) waiting")
                        .font(BrandTheme.secondaryFont())
                        .foregroundStyle(BrandTheme.muted)
                }
            }

            HStack(spacing: 10) {
                BrandSecondaryButton(title: "Pause incoming requests") {
                    onPauseToggle()
                }
                .accessibilityLabel("Pause incoming requests")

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

/// Non-activating floating prompt (FR-078); wired from AppDelegate.presentIncomingPrompt.
final class IncomingRequestPromptController: NSWindowController, NSWindowDelegate {
    private let viewModel: IncomingRequestPromptViewModel
    private let deadlineNanos: UInt64
    private var countdownTimer: Timer?
    private var resolved = false

    private let onAccept: (ObjectIdentifier) -> Void
    private let onDecline: (ObjectIdentifier) -> Void
    private let onPauseToggle: () -> Void

    init(
        snapshot: IncomingPromptSnapshot,
        incomingPaused: Bool,
        onAccept: @escaping (ObjectIdentifier) -> Void,
        onDecline: @escaping (ObjectIdentifier) -> Void,
        onPauseToggle: @escaping () -> Void
    ) {
        self.deadlineNanos = snapshot.deadlineNanos
        self.onAccept = onAccept
        self.onDecline = onDecline
        self.onPauseToggle = onPauseToggle
        let vm = IncomingRequestPromptViewModel(
            snapshot: snapshot,
            incomingPaused: incomingPaused
        )
        self.viewModel = vm

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 200),
            styleMask: [.nonactivatingPanel, .titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "Incoming connection"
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

        let root = IncomingRequestPromptView(
            viewModel: vm,
            onPauseToggle: { [weak self] in self?.handlePauseToggle() },
            onDecline: { [weak self] in self?.handleDecline() },
            onAccept: { [weak self] in self?.handleAccept() }
        )
        panel.contentView = NSHostingView(rootView: root)
        positionTopRight(panel)
        startCountdown()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func markResolved() {
        resolved = true
    }

    func updateSnapshot(_ snapshot: IncomingPromptSnapshot) {
        viewModel.snapshot = snapshot
        startCountdown()
    }

    func setIncomingPaused(_ paused: Bool) {
        viewModel.incomingPaused = paused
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

    private func handlePauseToggle() {
        onPauseToggle()
    }

    private func handleAccept() {
        resolved = true
        onAccept(viewModel.snapshot.sessionToken)
        close()
    }

    private func handleDecline() {
        resolved = true
        onDecline(viewModel.snapshot.sessionToken)
        close()
    }

    func windowWillClose(_ notification: Notification) {
        countdownTimer?.invalidate()
        if !resolved {
            onDecline(viewModel.snapshot.sessionToken)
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
            close()
            return
        }
        let seconds = (deadlineNanos &- now) / 1_000_000_000
        viewModel.updateCountdown(remainingSeconds: seconds)
    }
}
