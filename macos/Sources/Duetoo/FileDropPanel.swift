import AppKit
import DuetooCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class FileDropPanelViewModel: ObservableObject {
    @Published var targets: [FileDropTargetRow] = []
    @Published var transferRows: [TransferListRow] = []
    @Published var statusMessage: String = ""
    @Published var hoveringDeviceId: Data?

    private weak var server: NetworkServer?
    private let onOffer: (Data, [URL]) -> Void

    init(server: NetworkServer, onOffer: @escaping (Data, [URL]) -> Void) {
        self.server = server
        self.onOffer = onOffer
        refresh()
    }

    func refresh() {
        guard let server else { return }
        targets = server.fileDropTargets()
        transferRows = TransferListPresenter.rows(from: server.transferSnapshots())
    }

    func showError(_ message: String) {
        statusMessage = message
    }

    func handleDrop(deviceId: Data, providers: [NSItemProvider]) -> Bool {
        resolveFileURLs(from: providers) { [weak self] urls, errorMessage in
            guard let self else { return }
            if let errorMessage {
                self.statusMessage = errorMessage
                return
            }
            self.statusMessage = ""
            self.onOffer(deviceId, urls)
            self.refresh()
        }
        return true
    }

    func cancelTransfers() {
        server?.cancelFileTransfers(forDeviceId: nil)
        refresh()
    }

    func reveal(name: String) {
        let downloads = FileManager.default.urls(
            for: .downloadsDirectory,
            in: .userDomainMask
        ).first!
        let folder = downloads.appendingPathComponent("Duetoo", isDirectory: true)
        let url = folder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(folder)
        }
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func resolveFileURLs(
        from providers: [NSItemProvider],
        completion: @escaping ([URL], String?) -> Void
    ) {
        let fileProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard !fileProviders.isEmpty else {
            completion([], "Drop files only (folders are not supported).")
            return
        }
        var urls: [URL] = []
        var remaining = fileProviders.count
        var refusedFolder = false
        for provider in fileProviders {
            provider.loadItem(
                forTypeIdentifier: UTType.fileURL.identifier,
                options: nil
            ) { item, _ in
                defer {
                    remaining -= 1
                    if remaining == 0 {
                        DispatchQueue.main.async {
                            if refusedFolder {
                                completion(
                                    [],
                                    "Folders can’t be sent — drop files only."
                                )
                            } else if urls.isEmpty {
                                completion([], "Couldn’t read the dropped items.")
                            } else {
                                completion(urls, nil)
                            }
                        }
                    }
                }
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let value = item as? URL {
                    url = value
                } else if let path = item as? String {
                    url = URL(fileURLWithPath: path)
                } else {
                    url = nil
                }
                guard let url else { return }
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(
                    atPath: url.path,
                    isDirectory: &isDir
                ) else { return }
                if isDir.boolValue {
                    refusedFolder = true
                    return
                }
                urls.append(url)
            }
        }
    }
}

struct FileDropPanelView: View {
    @ObservedObject var viewModel: FileDropPanelViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                if let mark = BrandAssets.loadMark() {
                    Image(nsImage: mark)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 36, height: 24)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("File Drop")
                        .font(BrandTheme.titleFont())
                        .foregroundStyle(BrandTheme.cream)
                    Text("Drop files onto a device tile to send.")
                        .font(BrandTheme.secondaryFont())
                        .foregroundStyle(BrandTheme.muted)
                }
            }

            if viewModel.targets.isEmpty {
                Text("Connect a device that supports file transfer.")
                    .font(BrandTheme.bodyFont())
                    .foregroundStyle(BrandTheme.muted)
                    .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            } else {
                VStack(spacing: 10) {
                    ForEach(viewModel.targets, id: \.deviceId) { target in
                        FileDropTile(
                            target: target,
                            isTargeted: hoveringBinding(for: target.deviceId),
                            onDrop: { providers in
                                guard target.enabled else { return false }
                                return viewModel.handleDrop(
                                    deviceId: target.deviceId,
                                    providers: providers
                                )
                            }
                        )
                    }
                }
            }

            if !viewModel.statusMessage.isEmpty {
                Text(viewModel.statusMessage)
                    .font(BrandTheme.secondaryFont())
                    .foregroundStyle(BrandTheme.sand)
            }

            if !viewModel.transferRows.isEmpty {
                Text("Recent transfers")
                    .font(BrandTheme.secondaryFont())
                    .foregroundStyle(BrandTheme.muted)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(
                        Array(viewModel.transferRows.enumerated()),
                        id: \.offset
                    ) { _, row in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title)
                                    .font(BrandTheme.bodyFont())
                                    .foregroundStyle(BrandTheme.cream)
                                Text(row.subtitle)
                                    .font(BrandTheme.secondaryFont())
                                    .foregroundStyle(BrandTheme.muted)
                                if row.progress > 0, row.progress < 1 {
                                    ProgressView(value: row.progress)
                                        .tint(BrandTheme.copper)
                                }
                            }
                            Spacer()
                            if row.canCancel {
                                BrandSecondaryButton(title: "Cancel") {
                                    viewModel.cancelTransfers()
                                }
                            }
                            if row.canReveal {
                                BrandSecondaryButton(title: "Show") {
                                    viewModel.reveal(name: row.title)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 420)
        .background(BrandTheme.ink)
    }

    private func hoveringBinding(for deviceId: Data) -> Binding<Bool> {
        Binding(
            get: { viewModel.hoveringDeviceId == deviceId },
            set: { hovering in
                viewModel.hoveringDeviceId = hovering ? deviceId : nil
            }
        )
    }
}

private struct FileDropTile: View {
    let target: FileDropTargetRow
    @Binding var isTargeted: Bool
    let onDrop: ([NSItemProvider]) -> Bool

    private var detailText: String {
        if isTargeted && target.enabled {
            return "Release to send to \(target.title)"
        }
        return target.detail
    }

    private var fillColor: Color {
        if isTargeted && target.enabled {
            return BrandTheme.inkRaised
        }
        return BrandTheme.inkRaised.opacity(0.55)
    }

    private var strokeColor: Color {
        if isTargeted && target.enabled {
            return BrandTheme.copper
        }
        return BrandTheme.inkLine
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(target.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(target.enabled ? BrandTheme.cream : BrandTheme.muted)
            Text(detailText)
                .font(BrandTheme.secondaryFont())
                .foregroundStyle(
                    isTargeted ? BrandTheme.sand : BrandTheme.muted
                )
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .background(tileBackground)
        .opacity(target.enabled ? 1 : 0.55)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted, perform: dropIfEnabled)
        .accessibilityLabel(target.title)
        .accessibilityHint(target.detail)
    }

    private var tileBackground: some View {
        RoundedRectangle(cornerRadius: BrandTheme.controlRadius)
            .fill(fillColor)
            .overlay(
                RoundedRectangle(cornerRadius: BrandTheme.controlRadius)
                    .stroke(strokeColor, lineWidth: 1)
            )
    }

    private func dropIfEnabled(_ providers: [NSItemProvider]) -> Bool {
        guard target.enabled else { return false }
        return onDrop(providers)
    }
}

/// Floating File Drop panel (drop tiles + recent transfers).
final class FileDropPanelController: NSWindowController, NSWindowDelegate {
    private let viewModel: FileDropPanelViewModel
    private var refreshTimer: Timer?

    init(
        server: NetworkServer,
        onOffer: @escaping (Data, [URL]) -> Void
    ) {
        let vm = FileDropPanelViewModel(server: server, onOffer: onOffer)
        self.viewModel = vm

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 360),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "File Drop"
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
        panel.contentView = NSHostingView(rootView: FileDropPanelView(viewModel: vm))
        positionNearStatusItem(panel)
        startRefresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func showError(_ message: String) {
        viewModel.showError(message)
    }

    func refresh() {
        viewModel.refresh()
        startRefresh()
    }

    private func positionNearStatusItem(_ panel: NSPanel) {
        guard let screen = NSScreen.main else {
            panel.center()
            return
        }
        let frame = screen.visibleFrame
        var origin = frame.origin
        origin.x = frame.midX - panel.frame.width / 2
        origin.y = frame.maxY - panel.frame.height - 48
        panel.setFrameOrigin(origin)
    }

    private func startRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = CommonModeTimer.scheduleRepeating(every: 0.5) { [weak self] _ in
            Task { @MainActor in self?.viewModel.refresh() }
        }
    }

    func windowWillClose(_ notification: Notification) {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }
}
