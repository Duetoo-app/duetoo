import Foundation
import CryptoKit
import DuetooCore

/// CryptoKit adapter for Spec 021 incremental SHA-256.
public final class CryptoKitIncrementalHasher: IncrementalHasher {
    private var hash = SHA256()

    public init() {}

    public func update(_ data: Data) {
        hash.update(data: data)
    }

    public func finalize() -> Data {
        Data(hash.finalize())
    }
}

public struct CryptoKitHasherFactory: IncrementalHasherFactory {
    public init() {}

    public func make() -> IncrementalHasher {
        CryptoKitIncrementalHasher()
    }
}
