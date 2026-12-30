import Foundation
import CryptoKit
import DuetooCore

final class FakeHasher: IncrementalHasher {
    private var hash = SHA256()

    func update(_ data: Data) {
        hash.update(data: data)
    }

    func finalize() -> Data {
        Data(hash.finalize())
    }
}

struct FakeHasherFactory: IncrementalHasherFactory {
    func make() -> IncrementalHasher { FakeHasher() }
}

final class MemoryFileSource: FileSource {
    var payload: Data
    var modifiedMillis: Int64
    var sizeOverride: UInt64?
    var failRead = false
    var changed = false

    init(payload: Data, modifiedMillis: Int64 = 1) {
        self.payload = payload
        self.modifiedMillis = modifiedMillis
    }

    var size: UInt64 { sizeOverride ?? UInt64(payload.count) }

    func read(offset: UInt64, length: Int) throws -> Data {
        if failRead { throw NSError(domain: "src", code: 1) }
        let start = Int(offset)
        let end = min(payload.count, start + length)
        guard start <= payload.count else { return Data() }
        return payload.subdata(in: start..<end)
    }

    func stillMatches(size: UInt64, modifiedMillis: Int64) -> Bool {
        !changed && size == self.size && modifiedMillis == self.modifiedMillis
    }
}

final class MemoryFileSink: FileSink {
    var bytes = Data()
    var durableOffset: UInt64 = 0
    var publishedName: String?
    var aborted = false
    var failWrite = false
    var failPublish = false
    var deferredWrite: (() -> Void)?

    func create(nameHint: String, transferId: Data) throws {
        _ = nameHint
        _ = transferId
        bytes = Data()
        durableOffset = 0
        publishedName = nil
        aborted = false
    }

    func write(offset: UInt64, bytes chunk: Data) throws {
        if failWrite { throw NSError(domain: "sink", code: 1) }
        if let deferredWrite {
            self.deferredWrite = nil
            deferredWrite()
        }
        let start = Int(offset)
        if bytes.count < start + chunk.count {
            bytes.append(Data(count: start + chunk.count - bytes.count))
        }
        bytes.replaceSubrange(start..<(start + chunk.count), with: chunk)
        durableOffset = UInt64(bytes.count)
    }

    func truncate(to offset: UInt64) throws {
        if offset < bytes.count {
            bytes = bytes.prefix(Int(offset))
        }
        durableOffset = offset
    }

    func publish(finalName: String) throws -> String {
        if failPublish { throw NSError(domain: "sink", code: 2) }
        publishedName = finalName
        return finalName
    }

    func abort() {
        aborted = true
        bytes = Data()
        durableOffset = 0
    }

    func reopen(bytesDurable: UInt64) throws {
        durableOffset = min(bytesDurable, UInt64(bytes.count))
    }

    func readPrefix(length: UInt64) throws -> Data {
        Data(bytes.prefix(Int(length)))
    }
}

final class FixedFreeSpace: FreeSpaceProbe {
    var bytes: UInt64
    init(_ bytes: UInt64) { self.bytes = bytes }
    func availableBytes() -> UInt64 { bytes }
}

final class RecordingPrompter: ConsentPrompter {
    var lastRespond: ((ConsentDecision) -> Void)?
    var cancelled = false

    func prompt(
        deviceLabel: String,
        sanitizedNames: [String],
        fileCount: Int,
        totalSize: UInt64,
        risky: Bool,
        now: Int,
        respond: @escaping (ConsentDecision) -> Void
    ) {
        _ = (deviceLabel, sanitizedNames, fileCount, totalSize, risky, now)
        lastRespond = respond
    }

    func cancelPrompt() { cancelled = true }
}

struct FixedClock: TransferClock {
    var ms: Int
    func nowMs() -> Int { ms }
}

final class ToggleVideoHealth: VideoHealthSource {
    var unhealthy = false
    func isUnhealthy(now: Int) -> Bool {
        _ = now
        return unhealthy
    }
}
