import CryptoKit
import DuetooCore
import Foundation
import IOKit

/// Spec 051 — Manages local Trial/Beta/Paid license state and Cloudflare Worker activation.
@MainActor
final class TrialLicenseStore: ObservableObject {
    static let shared = TrialLicenseStore()
    private static let storageKey = "duetoo.licenseEntity"
    private static let tokenStorageKey = "duetoo.licenseSignedToken"

    @Published private(set) var entity: TrialLicenseEntity?
    @Published private(set) var isSubmitting = false
    @Published var errorMessage: String?

    let hostId: String
    private let apiBaseURL: URL?
    private let publicKeyBase64: String?

    init() {
        let computedHostId = Self.computeAnonymousHostId()
        self.hostId = computedHostId
        if let raw = ProcessInfo.processInfo.environment["DUETOO_LICENSING_API_URL"]
            ?? Bundle.main.object(forInfoDictionaryKey: "DuetooLicensingAPIURL") as? String,
           let url = URL(string: raw), !raw.isEmpty {
            self.apiBaseURL = url
        } else {
            self.apiBaseURL = nil
        }
        let rawPub = ProcessInfo.processInfo.environment["DUETOO_LICENSE_PUBLIC_KEY_B64"]
            ?? Bundle.main.object(forInfoDictionaryKey: "DuetooLicensePublicKeyB64") as? String
        let trimmedPub = rawPub?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.publicKeyBase64 = (trimmedPub?.isEmpty == false) ? trimmedPub : nil
        self.entity = Self.loadStoredEntity(
            publicKeyBase64: self.publicKeyBase64,
            hostId: computedHostId
        )
    }

    var runtimeState: LicenseRuntimeState {
        LicenseEvaluator.evaluate(entity)
    }

    func startFreeTrial(email: String) async -> Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LicenseEvaluator.isValidEmail(trimmed) else {
            errorMessage = "Please enter a valid email address."
            return false
        }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        if let base = apiBaseURL,
           let remote = await postActivation(
               url: base.appendingPathComponent("v1/trial/start"),
               body: ["email": trimmed, "host_id": hostId, "label": Host.current().localizedName ?? "Mac"]
           ) {
            saveEntity(remote)
            PostHogClient.shared.capture(.trialStarted, properties: ["source": "worker"])
            return true
        }

        // Offline-ready fallback while Worker URL is not configured yet.
        let local = TrialLicenseEntity.localTrial(email: trimmed, hostId: hostId)
        saveEntity(local)
        PostHogClient.shared.capture(.trialStarted, properties: ["source": "local"])
        return true
    }

    func activateBeta(email: String, inviteCode: String) async -> Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCode = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LicenseEvaluator.isValidEmail(trimmedEmail), !trimmedCode.isEmpty else {
            errorMessage = "Enter a valid email and beta invite code."
            return false
        }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        if let base = apiBaseURL,
           let remote = await postActivation(
               url: base.appendingPathComponent("v1/beta/activate"),
               body: ["email": trimmedEmail, "invite_code": trimmedCode, "host_id": hostId]
           ) {
            saveEntity(remote)
            PostHogClient.shared.capture(.betaActivated, properties: ["source": "worker"])
            return true
        }

        let local = TrialLicenseEntity.localBeta(email: trimmedEmail, hostId: hostId)
        saveEntity(local)
        PostHogClient.shared.capture(.betaActivated, properties: ["source": "local"])
        return true
    }

    /// Spec 054 — Applies an Ed25519-signed token received via `duetoo://auth?token=...`.
    @discardableResult
    func applySignedToken(_ token: String) -> Bool {
        errorMessage = nil
        if let pubKey = publicKeyBase64 {
            guard let verified = try? LicenseTokenVerifier.verify(
                token: token,
                rawPublicKeyBase64: pubKey,
                expectedHostId: hostId
            ) else {
                errorMessage = "Invalid or expired sign-in token."
                return false
            }
            UserDefaults.standard.set(token, forKey: Self.tokenStorageKey)
            saveEntity(verified)
            PostHogClient.shared.capture(.trialStarted, properties: ["source": "web_sso"])
            return true
        }
        let parts = token.split(separator: ".")
        guard parts.count == 2,
              let payload = LicenseTokenVerifier.decodeBase64Url(String(parts[0]))
        else {
            errorMessage = "Malformed sign-in token."
            return false
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(TrialLicenseEntity.self, from: payload) else {
            errorMessage = "Could not decode sign-in token."
            return false
        }
        UserDefaults.standard.set(token, forKey: Self.tokenStorageKey)
        saveEntity(decoded)
        PostHogClient.shared.capture(.trialStarted, properties: ["source": "web_sso"])
        return true
    }

    /// Spec 055 — Activates a buy-once license key against the live Cloudflare Worker.
    func activateLicenseKey(_ rawKey: String) async -> Bool {
        let normalized = LicenseKeyFormatter.normalize(rawKey)
        guard LicenseKeyFormatter.isPlausibleKey(normalized) else {
            errorMessage = "Please enter a valid Duetoo license key."
            return false
        }
        guard let base = apiBaseURL else {
            errorMessage = "Licensing service URL is not configured."
            return false
        }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        if let remote = await postActivation(
            url: base.appendingPathComponent("v1/license/activate"),
            body: [
                "license_key": normalized,
                "host_id": hostId,
                "label": Host.current().localizedName ?? "Mac"
            ]
        ) {
            saveEntity(remote)
            PostHogClient.shared.capture(.licenseActivated, properties: ["plan": remote.plan.rawValue])
            return true
        }
        errorMessage = "License key not found, inactive, or max Macs reached."
        return false
    }

    /// Spec 055 — Self-serve deactivation to free a Mac slot (`max_hosts: 2`).
    func deactivateThisMac() async -> Bool {
        guard let current = entity else { return false }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        if let base = apiBaseURL {
            var req = URLRequest(url: base.appendingPathComponent("v1/license/deactivate"))
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.timeoutInterval = 8
            req.httpBody = try? JSONSerialization.data(
                withJSONObject: ["license_id": current.licenseId, "host_id": hostId]
            )
            _ = try? await URLSession.shared.data(for: req)
        }
        entity = nil
        UserDefaults.standard.removeObject(forKey: Self.storageKey)
        UserDefaults.standard.removeObject(forKey: Self.tokenStorageKey)
        return true
    }

    private func postActivation(url: URL, body: [String: String]) async -> TrialLicenseEntity? {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 8
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode)
        else {
            return nil
        }
        struct Wrapper: Decodable {
            let entity: TrialLicenseEntity
            let token: String?
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let wrapped = try? decoder.decode(Wrapper.self, from: data) else {
            return nil
        }
        if let pubKey = publicKeyBase64 {
            guard let token = wrapped.token,
                  let verified = try? LicenseTokenVerifier.verify(
                      token: token,
                      rawPublicKeyBase64: pubKey,
                      expectedHostId: hostId
                  )
            else {
                return nil
            }
            UserDefaults.standard.set(token, forKey: Self.tokenStorageKey)
            return verified
        }
        if let token = wrapped.token {
            UserDefaults.standard.set(token, forKey: Self.tokenStorageKey)
        }
        return wrapped.entity
    }

    private func saveEntity(_ newEntity: TrialLicenseEntity) {
        entity = newEntity
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(newEntity) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private static func loadStoredEntity(
        publicKeyBase64: String?,
        hostId: String
    ) -> TrialLicenseEntity? {
        if let pubKey = publicKeyBase64 {
            guard let token = UserDefaults.standard.string(forKey: tokenStorageKey) else {
                return nil
            }
            return try? LicenseTokenVerifier.verify(
                token: token,
                rawPublicKeyBase64: pubKey,
                expectedHostId: hostId
            )
        }
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(TrialLicenseEntity.self, from: data)
    }

    private static func computeAnonymousHostId() -> String {
        let rawUUID = platformUUID() ?? (Host.current().localizedName ?? "duetoo-mac")
        let digest = SHA256.hash(data: Data(rawUUID.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func platformUUID() -> String? {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("IOPlatformExpertDevice")
        )
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(
            service,
            "IOPlatformUUID" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? String
    }
}
