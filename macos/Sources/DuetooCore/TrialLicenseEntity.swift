import Foundation

/// Spec 051 / Spec 031 — License & trial plan tiers.
public enum LicensePlan: String, Codable, CaseIterable, Equatable, Sendable {
    case beta14d = "beta_14d"
    case trial7d = "trial_7d"
    case standard = "standard"
    case pro = "pro"
    case founderPro = "founder_pro"

    public var isTimeLimited: Bool {
        self == .trial7d || self == .beta14d
    }

    public var includesProFeatures: Bool {
        self != .standard
    }
}

/// Spec 051 — Feature flags embedded in a signed License Entity.
public struct LicenseFeatureFlags: Codable, Equatable, Sendable {
    public var extendMirror: Bool
    public var fileDrop: Bool
    public var clipboard: Bool
    public var reverseCastControl: Bool
    public var sharedKm: Bool
    public var webcamMic: Bool
    public var multiTablet: Bool

    enum CodingKeys: String, CodingKey {
        case extendMirror = "extend_mirror"
        case fileDrop = "file_drop"
        case clipboard = "clipboard"
        case reverseCastControl = "reverse_cast_control"
        case sharedKm = "shared_km"
        case webcamMic = "webcam_mic"
        case multiTablet = "multi_tablet"
    }

    public init(
        extendMirror: Bool = true,
        fileDrop: Bool = true,
        clipboard: Bool = true,
        reverseCastControl: Bool = true,
        sharedKm: Bool = true,
        webcamMic: Bool = true,
        multiTablet: Bool = true
    ) {
        self.extendMirror = extendMirror
        self.fileDrop = fileDrop
        self.clipboard = clipboard
        self.reverseCastControl = reverseCastControl
        self.sharedKm = sharedKm
        self.webcamMic = webcamMic
        self.multiTablet = multiTablet
    }

    public static func forPlan(_ plan: LicensePlan) -> LicenseFeatureFlags {
        if plan == .standard {
            return LicenseFeatureFlags(
                extendMirror: true,
                fileDrop: true,
                clipboard: true,
                reverseCastControl: false,
                sharedKm: false,
                webcamMic: false,
                multiTablet: false
            )
        }
        return LicenseFeatureFlags()
    }
}

/// Spec 051 / Spec 031 — Structured license/trial entity stored locally on the host.
public struct TrialLicenseEntity: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var licenseId: String
    public var customerEmail: String
    public var plan: LicensePlan
    public var status: String
    public var issuedAt: Date
    public var expiresAt: Date?
    public var boundHostId: String
    public var features: LicenseFeatureFlags

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case licenseId = "license_id"
        case customerEmail = "customer_email"
        case plan
        case status
        case issuedAt = "issued_at"
        case expiresAt = "expires_at"
        case boundHostId = "bound_host_id"
        case features
    }

    public init(
        schemaVersion: Int = 1,
        licenseId: String,
        customerEmail: String,
        plan: LicensePlan,
        status: String = "active",
        issuedAt: Date,
        expiresAt: Date?,
        boundHostId: String,
        features: LicenseFeatureFlags? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.licenseId = licenseId
        self.customerEmail = customerEmail
        self.plan = plan
        self.status = status
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
        self.boundHostId = boundHostId
        self.features = features ?? LicenseFeatureFlags.forPlan(plan)
    }

    public static func localTrial(
        email: String,
        hostId: String,
        now: Date = Date(),
        days: Int = 7
    ) -> TrialLicenseEntity {
        let expires = now.addingTimeInterval(TimeInterval(days * 86_400))
        return TrialLicenseEntity(
            licenseId: "trl_local_\(UUID().uuidString.prefix(8))",
            customerEmail: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            plan: .trial7d,
            issuedAt: now,
            expiresAt: expires,
            boundHostId: hostId
        )
    }

    public static func localBeta(
        email: String,
        hostId: String,
        now: Date = Date(),
        days: Int = 14
    ) -> TrialLicenseEntity {
        let expires = now.addingTimeInterval(TimeInterval(days * 86_400))
        return TrialLicenseEntity(
            licenseId: "beta_local_\(UUID().uuidString.prefix(8))",
            customerEmail: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            plan: .beta14d,
            issuedAt: now,
            expiresAt: expires,
            boundHostId: hostId
        )
    }
}

/// Spec 051 — Evaluated runtime license state for UI badges and feature gating.
public enum LicenseRuntimeState: Equatable, Sendable {
    case unregistered
    case trialActive(daysLeft: Int)
    case betaActive(daysLeft: Int)
    case paidActive(plan: LicensePlan)
    case expired(plan: LicensePlan)

    public var isUsable: Bool {
        switch self {
        case .trialActive, .betaActive, .paidActive:
            return true
        case .unregistered, .expired:
            return false
        }
    }

    public func badgeText(language: AppLanguage) -> String? {
        let isAr = language == .arabic
        switch self {
        case .unregistered:
            return nil
        case .trialActive(let days):
            return isAr ? "تجربة · متبقي \(days) أيام" : "Trial · \(days)d left"
        case .betaActive(let days):
            return isAr ? "بيتا · متبقي \(days) أيام" : "Beta · \(days)d left"
        case .paidActive(let plan):
            switch plan {
            case .founderPro: return isAr ? "مؤسس Pro" : "Founder Pro"
            case .pro: return "Pro"
            case .standard: return "Standard"
            default: return "Pro"
            }
        case .expired:
            return isAr ? "انتهت الفترة التجريبية" : "Trial Expired"
        }
    }
}

/// Spec 051 — Pure evaluator for license/trial state and email validation.
public enum LicenseEvaluator {
    public static func evaluate(
        _ entity: TrialLicenseEntity?,
        now: Date = Date()
    ) -> LicenseRuntimeState {
        guard let entity, entity.status == "active" else {
            return .unregistered
        }
        if !entity.plan.isTimeLimited {
            return .paidActive(plan: entity.plan)
        }
        guard let expiresAt = entity.expiresAt else {
            return .expired(plan: entity.plan)
        }
        let remaining = expiresAt.timeIntervalSince(now)
        if remaining <= 0 {
            return .expired(plan: entity.plan)
        }
        let daysLeft = max(1, Int(ceil(remaining / 86_400.0)))
        return entity.plan == .beta14d
            ? .betaActive(daysLeft: daysLeft)
            : .trialActive(daysLeft: daysLeft)
    }

    public static func isValidEmail(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return false }
        let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains(".") else { return false }
        let domainParts = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        return domainParts.allSatisfy { !$0.isEmpty } && (domainParts.last?.count ?? 0) >= 2
    }
}
