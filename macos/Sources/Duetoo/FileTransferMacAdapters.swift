import Foundation
import DuetooCore
import DuetooCrypto

/// UserDefaults-backed Files On/Off store (own consent store; no TrustRecord).
final class UserDefaultsFileTransferSettingsStore: FileTransferSettingsStore {
    private let defaults: UserDefaults
    private let prefix = "duetoo.files.enabled."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load(deviceId: Data) -> TrustEpochStamped<Bool>? {
        let key = prefix + deviceId.hexString
        guard defaults.object(forKey: key) != nil else { return nil }
        let enabled = defaults.bool(forKey: key)
        let epochKey = key + ".epoch"
        let epoch = TrustEpoch(rawValue: UInt64(defaults.integer(forKey: epochKey)))
        return TrustEpochStamped(value: enabled, epoch: epoch)
    }

    func save(deviceId: Data, enabled: Bool, epoch: TrustEpoch) {
        let key = prefix + deviceId.hexString
        defaults.set(enabled, forKey: key)
        defaults.set(Int(epoch.rawValue), forKey: key + ".epoch")
    }

    func remove(deviceId: Data) {
        let key = prefix + deviceId.hexString
        defaults.removeObject(forKey: key)
        defaults.removeObject(forKey: key + ".epoch")
    }
}

final class FileJournalFileStore: JournalStore {
    private let directory: URL
    private var cache: [Data: FileTransferJournalEntry] = [:]

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        loadFromDisk()
    }

    func loadAll() -> [FileTransferJournalEntry] {
        Array(cache.values)
    }

    func upsert(_ entry: FileTransferJournalEntry) {
        cache[entry.transferId] = entry
        persist()
    }

    func remove(transferId: Data) {
        cache[transferId] = nil
        persist()
    }

    func removeAll(forDeviceId deviceId: Data) {
        cache = cache.filter { $0.value.deviceId != deviceId }
        persist()
    }

    private func loadFromDisk() {
        // v1: in-memory only across launches for sender; receiver journal
        // persistence is best-effort JSON sidecar (filled when resume slice expands).
        let url = directory.appendingPathComponent("journal.json")
        guard let data = try? Data(contentsOf: url),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return }
        for row in rows {
            guard let transferHex = row["transferId"] as? String,
                  let deviceHex = row["deviceId"] as? String,
                  let batchHex = row["batchId"] as? String
            else { continue }
            let entry = FileTransferJournalEntry(
                deviceId: deviceHex.hexData,
                transferId: transferHex.hexData,
                batchId: batchHex.hexData,
                batchIndex: UInt16(row["batchIndex"] as? Int ?? 0),
                batchCount: UInt16(row["batchCount"] as? Int ?? 1),
                batchTotalSize: UInt64(row["batchTotalSize"] as? Int ?? 0),
                sanitizedName: row["sanitizedName"] as? String ?? "file",
                fileSize: UInt64(row["fileSize"] as? Int ?? 0),
                bytesDurable: UInt64(row["bytesDurable"] as? Int ?? 0),
                createdAtMs: row["createdAtMs"] as? Int ?? 0
            )
            cache[entry.transferId] = entry
        }
    }

    private func persist() {
        let rows: [[String: Any]] = cache.values.map { entry in
            [
                "deviceId": entry.deviceId.hexString,
                "transferId": entry.transferId.hexString,
                "batchId": entry.batchId.hexString,
                "batchIndex": Int(entry.batchIndex),
                "batchCount": Int(entry.batchCount),
                "batchTotalSize": Int(entry.batchTotalSize),
                "sanitizedName": entry.sanitizedName,
                "fileSize": Int(entry.fileSize),
                "bytesDurable": Int(entry.bytesDurable),
                "createdAtMs": entry.createdAtMs
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rows) else { return }
        try? data.write(
            to: directory.appendingPathComponent("journal.json"),
            options: .atomic
        )
    }
}

/// POSIX partial file under ~/Downloads/Duetoo/.
final class PosixFileSink: FileSink {
    private var fileHandle: FileHandle?
    private var partialURL: URL?
    private(set) var durableOffset: UInt64 = 0
    private let folder: URL

    init(folder: URL? = nil) {
        if let folder {
            self.folder = folder
        } else {
            let downloads = FileManager.default.urls(
                for: .downloadsDirectory,
                in: .userDomainMask
            ).first!
            self.folder = downloads.appendingPathComponent("Duetoo", isDirectory: true)
        }
        try? FileManager.default.createDirectory(
            at: self.folder,
            withIntermediateDirectories: true
        )
    }

    func create(nameHint: String, transferId: Data) throws {
        _ = nameHint
        let name = ".\(transferId.hexString).duetoo-partial"
        let url = folder.appendingPathComponent(name)
        let path = url.path
        let fd = open(
            path,
            O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW,
            S_IRUSR | S_IWUSR
        )
        guard fd >= 0 else {
            throw NSError(domain: "PosixFileSink", code: Int(errno))
        }
        fileHandle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        partialURL = url
        durableOffset = 0
    }

    func write(offset: UInt64, bytes: Data) throws {
        guard let fileHandle else {
            throw NSError(domain: "PosixFileSink", code: 1)
        }
        try fileHandle.seek(toOffset: offset)
        try fileHandle.write(contentsOf: bytes)
        try fileHandle.synchronize()
        durableOffset = offset + UInt64(bytes.count)
    }

    func truncate(to offset: UInt64) throws {
        guard let fileHandle else { return }
        try fileHandle.truncate(atOffset: offset)
        durableOffset = offset
    }

    func publish(finalName: String) throws -> String {
        guard let partialURL else {
            throw NSError(domain: "PosixFileSink", code: 2)
        }
        try fileHandle?.synchronize()
        try fileHandle?.close()
        fileHandle = nil
        let unique = FileNameSanitizer.uniqueName(
            finalName,
            taken: Set(
                (try? FileManager.default.contentsOfDirectory(
                    atPath: folder.path
                )) ?? []
            )
        )
        let dest = folder.appendingPathComponent(unique)
        let result = renamex_np(
            partialURL.path,
            dest.path,
            UInt32(RENAME_EXCL)
        )
        if result != 0 {
            throw NSError(domain: "PosixFileSink", code: Int(errno))
        }
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload,
            kLSQuarantineAgentNameKey as String: "Duetoo"
        ]
        var mutable = dest
        try? mutable.setResourceValues(values)
        self.partialURL = nil
        return unique
    }

    func abort() {
        try? fileHandle?.close()
        fileHandle = nil
        if let url = partialURL {
            try? FileManager.default.removeItem(at: url)
        }
        self.partialURL = nil
        durableOffset = 0
    }

    func reopen(bytesDurable: UInt64) throws {
        // Resume reuses the existing partial by transferId naming in create().
        durableOffset = bytesDurable
    }

    func readPrefix(length: UInt64) throws -> Data {
        guard let partialURL else { return Data() }
        let handle = try FileHandle(forReadingFrom: partialURL)
        defer { try? handle.close() }
        return try handle.read(upToCount: Int(length)) ?? Data()
    }
}

final class UrlFileSource: FileSource {
    private let url: URL
    private(set) var size: UInt64
    private(set) var modifiedMillis: Int64

    init(url: URL) throws {
        self.url = url
        let values = try url.resourceValues(forKeys: [
            .fileSizeKey,
            .contentModificationDateKey,
            .isRegularFileKey
        ])
        guard values.isRegularFile == true else {
            throw NSError(domain: "UrlFileSource", code: 1)
        }
        size = UInt64(values.fileSize ?? 0)
        modifiedMillis = Int64(
            (values.contentModificationDate?.timeIntervalSince1970 ?? 0) * 1000
        )
    }

    func read(offset: UInt64, length: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: offset)
        return try handle.read(upToCount: length) ?? Data()
    }

    func stillMatches(size: UInt64, modifiedMillis: Int64) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [
            .fileSizeKey,
            .contentModificationDateKey
        ]) else { return false }
        let currentSize = UInt64(values.fileSize ?? 0)
        let currentModified = Int64(
            (values.contentModificationDate?.timeIntervalSince1970 ?? 0) * 1000
        )
        return currentSize == size && currentModified == modifiedMillis
    }
}

final class VolumeFreeSpaceProbe: FreeSpaceProbe {
    private let url: URL

    init(url: URL) {
        self.url = url
    }

    func availableBytes() -> UInt64 {
        let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey
        ])
        if let capacity = values?.volumeAvailableCapacityForImportantUsage {
            return UInt64(capacity)
        }
        return 0
    }
}

/// Consent prompt bridge — AppKit panel fills this in later; default declines in tests.
final class PendingConsentPrompter: ConsentPrompter {
    var onPrompt: (
        (
            _ deviceLabel: String,
            _ names: [String],
            _ count: Int,
            _ total: UInt64,
            _ risky: Bool,
            _ respond: @escaping (ConsentDecision) -> Void
        ) -> Void
    )?

    // Matches ConsentPrompter; count is fixed by Spec 021 prompt fields.
    // swiftlint:disable:next function_parameter_count
    func prompt(
        deviceLabel: String,
        sanitizedNames: [String],
        fileCount: Int,
        totalSize: UInt64,
        risky: Bool,
        now: Int,
        respond: @escaping (ConsentDecision) -> Void
    ) {
        _ = now
        if let onPrompt {
            onPrompt(deviceLabel, sanitizedNames, fileCount, totalSize, risky, respond)
        }
    }

    var onCancelPrompt: (() -> Void)?

    func cancelPrompt() {
        onCancelPrompt?()
    }
}

final class LinkHealthVideoSource: VideoHealthSource {
    var provider: () -> ControlLinkHealth = { .idle }

    func isUnhealthy(now: Int) -> Bool {
        _ = now
        let health = provider()
        if let age = health.oldestUnconfirmedVideoSendAge, age > 1_000 {
            return true
        }
        return false
    }
}

private extension Data {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}

private extension String {
    var hexData: Data {
        var data = Data()
        var index = startIndex
        while index < endIndex {
            let next = self.index(index, offsetBy: 2, limitedBy: endIndex) ?? endIndex
            if let byte = UInt8(self[index..<next], radix: 16) {
                data.append(byte)
            }
            index = next
        }
        return data
    }
}
