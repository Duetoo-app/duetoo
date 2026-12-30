// swiftlint:disable file_length
import AppKit
import DuetooCore
import SwiftUI

@MainActor
final class PairingPanelViewModel: ObservableObject {
    @Published var model: PairingPanelModel
    let openReason: PairingPanelOpenReason
    var hasPendingSession: Bool

    init(
        model: PairingPanelModel,
        openReason: PairingPanelOpenReason,
        hasPendingSession: Bool
    ) {
        self.model = model
        self.openReason = openReason
        self.hasPendingSession = hasPendingSession
    }

    func showWrongCode(triesLeft: Int) {
        model.applyWrongCode(remaining: triesLeft)
    }

    func showInvalidInput() {
        model.applyInvalidInput()
    }

    func updateCountdown(remainingSeconds: UInt64) {
        model.updateCountdown(remainingSeconds: remainingSeconds)
    }

    func updateQrCountdown(remainingSeconds: UInt64) {
        model.updateQrCountdown(remainingSeconds: remainingSeconds)
    }
}

struct PairingPanelView: View {
    @ObservedObject var viewModel: PairingPanelViewModel
    @ObservedObject private var languageStore = AppLanguageStore.shared
    @FocusState private var codeFocused: Bool
    var onPair: () -> Void
    var onDecline: () -> Void
    var onClose: () -> Void
    var onNewQRCode: () -> Void
    var onOptionsChanged: ((DevicePermission, Bool, Bool) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            tabBar
            if viewModel.model.tab == .enterCode {
                enterCodeTab
            } else {
                scanQRTab
            }
            PairingPanelOptionsChrome(
                viewModel: viewModel,
                onPair: onPair,
                onDecline: onDecline,
                onClose: onClose,
                onOptionsChanged: onOptionsChanged
            )
        }
        .padding(20)
        .frame(width: 460)
        .background(BrandTheme.ink)
        .environment(\.layoutDirection, languageStore.layoutDirection)
        .environment(\.locale, languageStore.locale)
        .onAppear {
            if viewModel.model.tab == .enterCode {
                codeFocused = true
            }
            emitOptionsChanged()
        }
        .onChange(of: viewModel.model.permission) { _, _ in emitOptionsChanged() }
        .onChange(of: viewModel.model.remember) { _, _ in emitOptionsChanged() }
        .onChange(of: viewModel.model.startStreamingImmediately) { _, _ in
            emitOptionsChanged()
        }
        .onExitCommand { onDecline() }
    }

    private func emitOptionsChanged() {
        onOptionsChanged?(
            viewModel.model.permission,
            viewModel.model.remember,
            viewModel.model.startStreamingImmediately
        )
    }

    private var header: some View {
        HStack(alignment: .center) {
            if let mark = BrandAssets.loadMark() {
                Image(nsImage: mark)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 42, height: 28)
                    .accessibilityHidden(true)
            }
            Spacer()
            Text(
                viewModel.openReason == .pairNewDevice
                    ? languageStore.t("pairing.title.waiting")
                    : languageStore.t("pairing.title.default")
            )
                .font(BrandTheme.titleFont())
                .foregroundStyle(BrandTheme.cream)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            tabButton(languageStore.t("pairing.tab.enter_code"), tab: .enterCode)
            tabButton(languageStore.t("pairing.tab.scan_qr"), tab: .scanQR)
        }
        .padding(4)
        .background(BrandTheme.inkRaised)
        .clipShape(RoundedRectangle(cornerRadius: BrandTheme.controlRadius))
    }

    private func tabButton(_ title: String, tab: PairingPanelTab) -> some View {
        let selected = viewModel.model.tab == tab
        return Button {
            viewModel.model.tab = tab
        } label: {
            Text(title)
                .font(BrandTheme.bodyFont().weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? BrandTheme.onCopper : BrandTheme.cream)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(selected ? BrandTheme.copper : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: BrandTheme.controlRadius - 4))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var enterCodeTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            deviceHeader
            Text(languageStore.t("pairing.enter_code.hint"))
                .font(BrandTheme.bodyFont())
                .foregroundStyle(BrandTheme.muted)
            otpRow
            if let error = viewModel.model.errorText {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(BrandTheme.sand)
                    Text(error)
                        .font(BrandTheme.secondaryFont())
                        .foregroundStyle(BrandTheme.sand)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(14)
        .background(BrandTheme.inkRaised)
        .clipShape(RoundedRectangle(cornerRadius: BrandTheme.cardRadius))
    }

    private var scanQRTab: some View {
        VStack(spacing: 12) {
            deviceHeader
            ZStack {
                RoundedRectangle(cornerRadius: BrandTheme.cardRadius)
                    .fill(BrandTheme.inkRaised)
                if let uri = viewModel.model.qrURI,
                   let image = PairingQRImage.make(from: uri) {
                    Image(nsImage: image)
                        .interpolation(.none)
                        .resizable()
                        .padding(16)
                        .frame(width: 240, height: 240)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    Text("QR code will appear when pairing starts")
                        .font(BrandTheme.secondaryFont())
                        .foregroundStyle(BrandTheme.muted)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            .frame(height: 272)
            Text("Scan this code with Duetoo on your device")
                .font(BrandTheme.bodyFont())
                .foregroundStyle(BrandTheme.muted)
            HStack {
                Text(viewModel.model.qrCountdownText)
                    .font(BrandTheme.bodyFont())
                    .foregroundStyle(BrandTheme.sand)
                Spacer()
                BrandSecondaryButton(title: "New code", action: onNewQRCode)
            }
        }
    }

    private var deviceHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !viewModel.model.deviceName.isEmpty {
                Text("\"\(viewModel.model.deviceName)\"")
                    .font(BrandTheme.bodyFont().weight(.semibold))
                    .foregroundStyle(BrandTheme.cream)
            }
            if !viewModel.model.address.isEmpty {
                Text(
                    "\(viewModel.model.address) · \(viewModel.model.transportLabel)"
                )
                .font(BrandTheme.bodyFont())
                .foregroundStyle(BrandTheme.cream)
                Text("name claimed by the device")
                    .font(BrandTheme.secondaryFont())
                    .foregroundStyle(BrandTheme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var otpRow: some View {
        HStack {
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { otpBox(at: $0) }
            }
            Text(" ")
                .accessibilityHidden(true)
            HStack(spacing: 6) {
                ForEach(3..<6, id: \.self) { otpBox(at: $0) }
            }
            Spacer()
            Text(viewModel.model.countdownText)
                .font(BrandTheme.bodyFont())
                .foregroundStyle(BrandTheme.sand)
        }
        .background {
            TextField("", text: bindingForCode)
                .textFieldStyle(.plain)
                .focused($codeFocused)
                .opacity(0.02)
                .frame(width: 1, height: 1)
                .onSubmit(onPair)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Six digit pairing code")
    }

    private var bindingForCode: Binding<String> {
        Binding(
            get: { viewModel.model.codeDigits },
            set: { newValue in
                viewModel.model.codeDigits = PairingDigitNormalizer.normalize(newValue)
                if viewModel.model.errorText != nil {
                    viewModel.model.clearError()
                }
            }
        )
    }

    private func otpBox(at index: Int) -> some View {
        let digits = viewModel.model.codeDigits
        let ch: String
        if index < digits.count {
            let digitIndex = digits.index(digits.startIndex, offsetBy: index)
            ch = String(digits[digitIndex])
        } else {
            ch = ""
        }
        let digitIndex = digits.count
        let focused = digitIndex == index
            || (digitIndex >= 6 && index == 5)
        return Text(ch)
            .font(BrandTheme.otpDigitFont())
            .foregroundStyle(BrandTheme.cream)
            .frame(width: 36, height: 44)
            .background(BrandTheme.inkRaised)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(
                        focused ? BrandTheme.copper : BrandTheme.inkLine,
                        lineWidth: focused ? 2 : 1
                    )
            )
            .accessibilityHidden(true)
    }

}

/// Permission pill, Remember / auto-start toggles, and footer actions.
private struct PairingPanelOptionsChrome: View {
    @ObservedObject var viewModel: PairingPanelViewModel
    var onPair: () -> Void
    var onDecline: () -> Void
    var onClose: () -> Void
    var onOptionsChanged: ((DevicePermission, Bool, Bool) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            permissionPill
            toggles
            footerButtons
        }
    }

    private func emitOptionsChanged() {
        onOptionsChanged?(
            viewModel.model.permission,
            viewModel.model.remember,
            viewModel.model.startStreamingImmediately
        )
    }

    private var permissionPill: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Access")
                .font(BrandTheme.secondaryFont())
                .foregroundStyle(BrandTheme.muted)
            HStack(spacing: 0) {
                permissionSegment("View-only", permission: .viewOnly)
                permissionSegment("Allow Input/Control", permission: .control)
            }
            .padding(4)
            .background(BrandTheme.inkRaised)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(BrandTheme.inkLine, lineWidth: 1))
        }
    }

    private func permissionSegment(
        _ title: String,
        permission: DevicePermission
    ) -> some View {
        let selected = viewModel.model.permission == permission
        return Button {
            viewModel.model.permission = permission
            emitOptionsChanged()
        } label: {
            Text(title)
                .font(BrandTheme.secondaryFont().weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? BrandTheme.onCopper : BrandTheme.cream)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected ? BrandTheme.copper : Color.clear)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var toggles: some View {
        VStack(alignment: .leading, spacing: 8) {
            BrandToggle(
                title: "Remember this device",
                isOn: Binding(
                    get: { viewModel.model.remember },
                    set: {
                        viewModel.model.remember = $0
                        emitOptionsChanged()
                    }
                )
            )
            BrandToggle(
                title: "Start streaming immediately",
                isOn: Binding(
                    get: { viewModel.model.startStreamingImmediately },
                    set: {
                        viewModel.model.startStreamingImmediately = $0
                        emitOptionsChanged()
                    }
                )
            )
        }
    }

    @ViewBuilder
    private var footerButtons: some View {
        HStack {
            Spacer()
            if viewModel.model.tab == .scanQR && !viewModel.hasPendingSession {
                BrandSecondaryButton(title: "Close", action: onClose)
            } else {
                BrandSecondaryButton(
                    title: viewModel.model.tab == .enterCode ? "Decline" : "Close",
                    action: onDecline
                )
            }
            if viewModel.model.tab == .enterCode && viewModel.hasPendingSession {
                BrandPrimaryButton(title: "Pair", action: onPair)
            }
        }
    }
}

struct BrandToggle: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
                .font(BrandTheme.bodyFont())
                .foregroundStyle(BrandTheme.cream)
        }
        .toggleStyle(BrandSwitchToggleStyle())
    }
}

struct BrandSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            RoundedRectangle(cornerRadius: 12)
                .fill(configuration.isOn ? BrandTheme.copper : BrandTheme.inkLine)
                .frame(width: 44, height: 26)
                .overlay(
                    Circle()
                        .fill(BrandTheme.cream)
                        .frame(width: 20, height: 20)
                        .offset(x: configuration.isOn ? 9 : -9)
                )
                .onTapGesture { configuration.isOn.toggle() }
        }
    }
}

/// Floating branded pairing panel hosted in `NSPanel`.
final class PairingPanelController: NSWindowController, NSWindowDelegate {
    private let viewModel: PairingPanelViewModel
    private var sessionKey: ObjectIdentifier?
    private let onSubmit: (
        ObjectIdentifier,
        String,
        DevicePermission,
        Bool,
        Bool
    ) -> Void
    private let onReject: (ObjectIdentifier) -> Void
    private let onNewQRCode: (() -> Void)?
    private let onOptionsChanged: ((DevicePermission, Bool, Bool) -> Void)?
    /// Fired when the panel closes without a pending session reject (e.g. QR tab).
    private let onDismiss: (() -> Void)?
    private var pairingDeadlineNanos: UInt64
    private var qrDeadlineNanos: UInt64?
    private var countdownTimer: Timer?
    private var resolved = false

    init(
        request: PairingPanelRequest?,
        openReason: PairingPanelOpenReason = .incomingAccept,
        qrURI: String? = nil,
        pairingDeadlineNanos: UInt64? = nil,
        qrDeadlineNanos: UInt64? = nil,
        onSubmit: @escaping (
            ObjectIdentifier,
            String,
            DevicePermission,
            Bool,
            Bool
        ) -> Void,
        onReject: @escaping (ObjectIdentifier) -> Void,
        onNewQRCode: (() -> Void)? = nil,
        onOptionsChanged: ((DevicePermission, Bool, Bool) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        var model = PairingPanelModel.initial(reason: openReason)
        if let request {
            model.deviceName = request.name
            model.address = request.address
            model.transportLabel = request.transport.label
            model.tab = .enterCode
        }
        model.qrURI = qrURI
        if openReason == .pairNewDevice {
            model.tab = .scanQR
        }
        let hasSession = request != nil
        let vm = PairingPanelViewModel(
            model: model,
            openReason: openReason,
            hasPendingSession: hasSession
        )
        self.viewModel = vm
        self.sessionKey = request?.sessionKey
        self.onSubmit = onSubmit
        self.onReject = onReject
        self.onNewQRCode = onNewQRCode
        self.onOptionsChanged = onOptionsChanged
        self.onDismiss = onDismiss
        self.pairingDeadlineNanos = pairingDeadlineNanos
            ?? request?.deadlineNanos
            ?? DispatchTime.now().uptimeNanoseconds &+ 120 * 1_000_000_000
        self.qrDeadlineNanos = qrDeadlineNanos

        let panel = Self.makeChromePanel(
            title: openReason == .pairNewDevice
                ? "Waiting for new device"
                : "Pair a device"
        )
        super.init(window: panel)
        panel.delegate = self
        installRootView(viewModel: vm)
        startCountdown()
        // Sync initial panel defaults into the host QR approval snapshot.
        onOptionsChanged?(
            vm.model.permission,
            vm.model.remember,
            vm.model.startStreamingImmediately
        )
    }

    private static func makeChromePanel(title: String) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 560),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = title
        panel.isReleasedWhenClosed = false
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = NSColor(BrandTheme.ink)
        panel.center()
        return panel
    }

    private func installRootView(viewModel: PairingPanelViewModel) {
        let root = PairingPanelView(
            viewModel: viewModel,
            onPair: { [weak self] in self?.pairTapped() },
            onDecline: { [weak self] in self?.declineTapped() },
            onClose: { [weak self] in self?.closeWithoutReject() },
            onNewQRCode: { [weak self] in self?.onNewQRCode?() },
            onOptionsChanged: { [weak self] permission, remember, start in
                self?.onOptionsChanged?(permission, remember, start)
            }
        )
        window?.contentView = NSHostingView(rootView: root)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Backward-compatible initializer for incoming pairing requests.
    convenience init(
        request: PairingPanelRequest,
        onSubmit: @escaping (
            ObjectIdentifier,
            String,
            DevicePermission,
            Bool
        ) -> Void,
        onReject: @escaping (ObjectIdentifier) -> Void
    ) {
        self.init(
            request: request,
            openReason: .incomingAccept,
            qrURI: nil,
            pairingDeadlineNanos: request.deadlineNanos,
            qrDeadlineNanos: nil,
            onSubmit: { key, code, permission, remember, _ in
                onSubmit(key, code, permission, remember)
            },
            onReject: onReject,
            onNewQRCode: nil
        )
    }

    func showWrongCode(triesLeft: Int) {
        Task { @MainActor in
            viewModel.showWrongCode(triesLeft: triesLeft)
        }
    }

    func showInvalidInput() {
        Task { @MainActor in
            viewModel.showInvalidInput()
        }
    }

    func markResolved() {
        resolved = true
    }

    func updateQR(uri: String?, deadlineNanos: UInt64?) {
        Task { @MainActor in
            viewModel.model.qrURI = uri
            qrDeadlineNanos = deadlineNanos
        }
    }

    func updateRequest(_ request: PairingPanelRequest) {
        Task { @MainActor in
            sessionKey = request.sessionKey
            pairingDeadlineNanos = request.deadlineNanos
            viewModel.hasPendingSession = true
            viewModel.model.tab = .enterCode
            viewModel.model.deviceName = request.name
            viewModel.model.address = request.address
            viewModel.model.transportLabel = request.transport.label
        }
    }

    private func pairTapped() {
        guard let sessionKey else { return }
        let code = PairingDigitNormalizer.normalize(viewModel.model.codeDigits)
        onSubmit(
            sessionKey,
            code,
            viewModel.model.permission,
            viewModel.model.remember,
            viewModel.model.startStreamingImmediately
        )
    }

    private func declineTapped() {
        guard let sessionKey else {
            closeWithoutReject()
            return
        }
        resolved = true
        onReject(sessionKey)
        close()
    }

    private func closeWithoutReject() {
        resolved = true
        onDismiss?()
        close()
    }

    func windowWillClose(_ notification: Notification) {
        countdownTimer?.invalidate()
        if !resolved {
            if let sessionKey {
                onReject(sessionKey)
            } else {
                onDismiss?()
            }
        }
    }

    private func startCountdown() {
        refreshCountdown()
        countdownTimer = CommonModeTimer.scheduleRepeating(every: 1) { [weak self] _ in
            Task { @MainActor in self?.refreshCountdown() }
        }
    }

    @MainActor
    private func refreshCountdown() {
        let now = DispatchTime.now().uptimeNanoseconds
        if let qrDeadline = qrDeadlineNanos {
            if now >= qrDeadline {
                viewModel.updateQrCountdown(remainingSeconds: 0)
            } else {
                let seconds = (qrDeadline &- now) / 1_000_000_000
                viewModel.updateQrCountdown(remainingSeconds: seconds)
            }
        }

        if now >= pairingDeadlineNanos {
            viewModel.updateCountdown(remainingSeconds: 0)
            resolved = true
            countdownTimer?.invalidate()
            close()
            return
        }
        let seconds = (pairingDeadlineNanos &- now) / 1_000_000_000
        viewModel.updateCountdown(remainingSeconds: seconds)
    }
}
