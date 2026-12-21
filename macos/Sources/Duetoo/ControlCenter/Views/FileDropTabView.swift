import AppKit
import DuetooCore
import SwiftUI
import UniformTypeIdentifiers

struct FileDropTabView: View {
    @ObservedObject var store: ControlCenterStore
    @State private var hoveringDeviceId: Data?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 16)

            Rectangle()
                .fill(BrandTheme.hairline)
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if store.fileDropTargets.isEmpty {
                        emptyTargetsCard
                    } else {
                        VStack(spacing: 12) {
                            ForEach(store.fileDropTargets, id: \.deviceId) { target in
                                dropTargetCard(target)
                            }
                        }
                    }

                    if !store.fileDropStatusMessage.isEmpty {
                        Text(store.fileDropStatusMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(BrandTheme.sand)
                    }

                    if !store.transferRows.isEmpty {
                        transfersSection
                    }
                }
                .padding(24)
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("File Drop")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)

                Text("Drag & drop files onto a connected device or choose files to send")
                    .font(.system(size: 12.5))
                    .foregroundStyle(BrandTheme.muted)
            }
            Spacer()
        }
    }

    private var emptyTargetsCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 26))
                .foregroundStyle(BrandTheme.muted)
            Text("No File Drop targets available")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)
            Text(
                "Connect a device that supports File Drop and keep Files enabled "
                    + "to transfer files between Mac and Android."
            )
                .font(.system(size: 12.5))
                .foregroundStyle(BrandTheme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(BrandTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(BrandTheme.hairline, lineWidth: 1)
        )
    }

    private func dropTargetCard(_ target: FileDropTargetRow) -> some View {
        let isTargeted = hoveringDeviceId == target.deviceId && target.enabled
        return VStack(alignment: .leading, spacing: 10) {
            dropTargetHeader(target: target, isTargeted: isTargeted)
            dropZoneBox(enabled: target.enabled, isTargeted: isTargeted)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(BrandTheme.cardSurface))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(isTargeted ? BrandTheme.copper : BrandTheme.hairline, lineWidth: 1)
        )
        .onDrop(
            of: [UTType.fileURL],
            isTargeted: Binding(
                get: { hoveringDeviceId == target.deviceId },
                set: { hovering in hoveringDeviceId = hovering ? target.deviceId : nil }
            )
        ) { providers in
            guard target.enabled else { return false }
            return handleDrop(deviceId: target.deviceId, providers: providers)
        }
    }

    private func dropTargetHeader(target: FileDropTargetRow, isTargeted: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(target.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                Text(isTargeted ? "Release to send to \(target.title)" : target.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(isTargeted ? BrandTheme.sand : BrandTheme.muted)
            }

            Spacer()

            if target.enabled {
                Button("Choose Files…") {
                    pickFiles(for: target.deviceId)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(BrandTheme.onCopper)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(BrandTheme.warmCopperGradient))
                .buttonStyle(.plain)
            }
        }
    }

    private func dropZoneBox(enabled: Bool, isTargeted: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 14))
                .foregroundStyle(isTargeted ? BrandTheme.copper : BrandTheme.muted)
            Text(
                enabled
                    ? "Drop files anywhere on this card"
                    : "Enable File Drop for this device to send files"
            )
            .font(.system(size: 12))
            .foregroundStyle(BrandTheme.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.24)))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    isTargeted ? BrandTheme.copper : BrandTheme.hairline,
                    style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                )
        )
    }

    private var transfersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent Transfers")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)

            VStack(spacing: 8) {
                ForEach(Array(store.transferRows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(BrandTheme.cream)
                            Text(row.subtitle)
                                .font(.system(size: 11.5))
                                .foregroundStyle(BrandTheme.muted)
                            if row.progress > 0, row.progress < 1 {
                                ProgressView(value: row.progress)
                                    .tint(BrandTheme.copper)
                            }
                        }

                        Spacer()

                        if row.canCancel {
                            Button("Cancel") { store.cancelTransfers() }
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(BrandTheme.muted)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(Color.white.opacity(0.06))
                                )
                                .buttonStyle(.plain)
                        }

                        if row.canReveal {
                            Button("Show in Finder") {
                                store.revealDownloadedFile(name: row.title)
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(BrandTheme.copper)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(Color.white.opacity(0.06))
                            )
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(BrandTheme.cardSurface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(BrandTheme.hairline, lineWidth: 1)
                    )
                }
            }
        }
    }

    private func pickFiles(for deviceId: Data) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            store.fileDropStatusMessage = ""
            store.offerFiles(panel.urls, to: deviceId)
        }
    }

    private func handleDrop(deviceId: Data, providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard !fileProviders.isEmpty else {
            store.fileDropStatusMessage = "Drop files only (folders are not supported)."
            return false
        }
        var urls: [URL] = []
        var remaining = fileProviders.count
        var refusedFolder = false
        for provider in fileProviders {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let url = Self.extractFileURL(from: item) {
                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                        if isDir.boolValue { refusedFolder = true } else { urls.append(url) }
                    }
                }
                remaining -= 1
                if remaining == 0 {
                    finishDrop(urls: urls, refusedFolder: refusedFolder, deviceId: deviceId)
                }
            }
        }
        return true
    }

    private func finishDrop(urls: [URL], refusedFolder: Bool, deviceId: Data) {
        Task { @MainActor in
            if refusedFolder {
                store.fileDropStatusMessage = "Folders can’t be sent — drop files only."
            } else if urls.isEmpty {
                store.fileDropStatusMessage = "Couldn’t read the dropped items."
            } else {
                store.fileDropStatusMessage = ""
                store.offerFiles(urls, to: deviceId)
            }
        }
    }

    private static func extractFileURL(from item: NSSecureCoding?) -> URL? {
        if let data = item as? Data {
            return URL(dataRepresentation: data, relativeTo: nil)
        }
        if let url = item as? URL { return url }
        if let path = item as? String { return URL(fileURLWithPath: path) }
        return nil
    }
}
