import DuetooCore
import SwiftUI

/// Spec 051 — Bilingual Onboarding step for 7-Day Free Trial (no card) or 14-Day Closed Beta activation.
struct OnboardingTrialStep: View {
    let copy: OnboardingCopy
    let onActivated: () -> Void

    @ObservedObject private var licenseStore = TrialLicenseStore.shared
    @State private var mode: RegistrationMode = .trial
    @State private var email = ""
    @State private var inviteCode = ""

    private enum RegistrationMode: String, CaseIterable {
        case trial
        case beta
    }

    private var isAr: Bool { copy.language == .arabic }

    var body: some View {
        HStack(spacing: 38) {
            VStack(alignment: .leading, spacing: 14) {
                Text(isAr ? "ابدأ تجربتك المجانية" : "START YOUR FREE TRIAL")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.1)
                    .foregroundStyle(BrandTheme.copper)

                VStack(alignment: .leading, spacing: 3) {
                    Text(isAr ? "7 أيام مجانًا." : "7 days free.")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(BrandTheme.cream)
                    Text(isAr ? "بدون بطاقة بنكية." : "No credit card.")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(BrandTheme.copperGradient)
                }

                Text(
                    isAr
                        ? "جرّب كل ميزات Pro بالكامل (الشاشة الممتدة، التحكم في الأندرويد، " +
                            "نقل الملفات، والماوس المشترك) قبل ما تشتري."
                        : "Try every Pro feature — Extended Display, Reverse Cast, " +
                            "File Drop, and Shared Mouse — before buying once."
                )
                .font(.system(size: 14))
                .foregroundStyle(BrandTheme.muted)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            registrationCard
                .frame(width: 340)
        }
    }

    private var registrationCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if licenseStore.runtimeState.isUsable,
               let badge = licenseStore.runtimeState.badgeText(language: copy.language) {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(BrandTheme.emerald)
                    Text(isAr ? "تم التفعيل بنجاح!" : "Activated!")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(BrandTheme.cream)
                    Text(badge)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(BrandTheme.emerald)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                Button {
                    if let url = AuthDeepLink.buildWebAuthURL(
                        hostId: licenseStore.hostId,
                        language: copy.language
                    ) {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "globe")
                            .font(.system(size: 13, weight: .semibold))
                        Text(
                            isAr
                                ? "متابعة عبر جوجل أو المتصفح (SSO)"
                                : "Continue with Google / Browser"
                        )
                        .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(BrandTheme.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(BrandTheme.cream))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    Rectangle().fill(BrandTheme.hairline).frame(height: 1)
                    Text(isAr ? "أو مباشرة هنا" : "or right here")
                        .font(.system(size: 11))
                        .foregroundStyle(BrandTheme.muted)
                    Rectangle().fill(BrandTheme.hairline).frame(height: 1)
                }

                modePicker

                VStack(alignment: .leading, spacing: 6) {
                    Text(isAr ? "البريد الإلكتروني" : "Email address")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(BrandTheme.muted)
                    TextField(isAr ? "name@example.com" : "you@example.com", text: $email)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5))
                        .foregroundStyle(BrandTheme.cream)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 10).fill(BrandTheme.ink))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(BrandTheme.hairlineStrong, lineWidth: 1))
                }

                if mode == .beta {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(isAr ? "كود الدعوة (البيتا 14 يوم)" : "Beta Invite Code (14 days)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(BrandTheme.muted)
                        TextField("DUETOO-BETA", text: $inviteCode)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(BrandTheme.cream)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 10).fill(BrandTheme.ink))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(BrandTheme.hairlineStrong, lineWidth: 1))
                    }
                }

                if let err = licenseStore.errorMessage {
                    Text(err)
                        .font(.system(size: 11.5))
                        .foregroundStyle(BrandTheme.sand)
                }

                Button {
                    Task {
                        let ok = mode == .trial
                            ? await licenseStore.startFreeTrial(email: email)
                            : await licenseStore.activateBeta(email: email, inviteCode: inviteCode)
                        if ok { onActivated() }
                    }
                } label: {
                    Text(
                        licenseStore.isSubmitting
                            ? (isAr ? "جاري التفعيل…" : "Activating…")
                            : (mode == .trial
                                ? (isAr ? "ابدأ 7 أيام مجانًا" : "Start 7-Day Free Trial")
                                : (isAr ? "فعّل البيتا (14 يوم)" : "Activate 14-Day Beta"))
                    )
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(BrandTheme.onCopper)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(BrandTheme.warmCopperGradient))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(licenseStore.isSubmitting)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 18).fill(BrandTheme.cardSurface))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(BrandTheme.hairlineStrong, lineWidth: 1))
    }

    private var modePicker: some View {
        HStack(spacing: 4) {
            modePill(.trial, label: isAr ? "تجربة 7 أيام" : "7-Day Trial")
            modePill(.beta, label: isAr ? "بيتا 14 يوم" : "14-Day Beta")
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10).fill(BrandTheme.ink))
    }

    private func modePill(_ target: RegistrationMode, label: String) -> some View {
        let selected = mode == target
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) { mode = target }
        } label: {
            Text(label)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? BrandTheme.onCopper : BrandTheme.cream)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(selected ? BrandTheme.copper : Color.clear))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}
