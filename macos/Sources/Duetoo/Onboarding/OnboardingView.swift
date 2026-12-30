import DuetooCore
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var viewModel: OnboardingViewModel
    @ObservedObject private var languageStore = AppLanguageStore.shared

    private var copy: OnboardingCopy { languageStore.copy }

    var body: some View {
        ZStack {
            ambientBackground

            VStack(spacing: 0) {
                topBrandBar
                    .padding(.top, 22)
                    .padding(.horizontal, 36)

                Spacer(minLength: 8)

                stepContent
                    .padding(.horizontal, 44)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(.easeInOut(duration: 0.25), value: viewModel.model.step)

                Spacer(minLength: 8)

                bottomBar
                    .padding(.horizontal, 36)
                    .padding(.bottom, 24)
            }
        }
        .frame(width: 860, height: 560)
        .environment(\.layoutDirection, languageStore.layoutDirection)
        .environment(\.locale, languageStore.locale)
        .preferredColorScheme(.dark)
    }

    private var ambientBackground: some View {
        ZStack {
            BrandTheme.ink
            RadialGradient(
                colors: [
                    BrandTheme.copper.opacity(0.14),
                    BrandTheme.bronze.opacity(0.04),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 460
            )

            VStack {
                Spacer()
                OnboardingBottomWave()
                    .stroke(BrandTheme.copper.opacity(0.12), lineWidth: 1.2)
                    .frame(height: 64)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var topBrandBar: some View {
        HStack {
            Spacer()
            HStack(spacing: 12) {
                Button {
                    languageStore.toggle()
                    PostHogClient.shared.capture(.onboardingLanguageToggled)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "globe")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(languageStore.language.switchButtonLabel)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(BrandTheme.cream)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(BrandTheme.cardSurface))
                    .overlay(Capsule().stroke(BrandTheme.hairlineStrong, lineWidth: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                if let lockup = BrandAssets.loadLockup() {
                    Image(nsImage: lockup)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(height: 22)
                        .opacity(0.9)
                } else {
                    Text("duetoo")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(BrandTheme.copperGradient)
                }
            }
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch viewModel.model.step {
        case .welcome:
            OnboardingWelcomeStep(copy: copy)
        case .trial:
            OnboardingTrialStep(copy: copy) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.advance()
                }
            }
        case .permissions:
            OnboardingPermissionsStep(
                permissions: viewModel.model.permissions,
                copy: copy,
                onOpenSettings: { kind in
                    viewModel.openSystemSettings(for: kind)
                }
            )
        case .pairing:
            OnboardingPairingStep(
                pairingMode: Binding(
                    get: { viewModel.model.pairingMode },
                    set: { viewModel.model.pairingMode = $0 }
                ),
                pairedDeviceName: viewModel.model.pairedDeviceName,
                copy: copy,
                onOpenPairingPanel: { viewModel.openPairingPanel() }
            )
        case .superpowers:
            OnboardingSuperpowersStep(copy: copy)
        case .ready:
            OnboardingReadyStep(copy: copy)
        }
    }

    private var bottomBar: some View {
        HStack {
            leftFooterAction
                .frame(width: 160, alignment: .leading)

            Spacer()

            progressDots

            Spacer()

            rightFooterAction
                .frame(width: 190, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var leftFooterAction: some View {
        switch viewModel.model.step {
        case .welcome:
            EmptyView()
        case .trial:
            footerSecondaryButton(copy.skipForNowButton) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.advance()
                }
            }
        case .permissions:
            footerSecondaryButton(copy.setUpLaterButton) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.skipPermissions()
                }
            }
        case .pairing:
            footerSecondaryButton(copy.skipForNowButton) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.skipPairing()
                }
            }
        case .superpowers, .ready:
            footerSecondaryButton(copy.backButton) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.goBack()
                }
            }
        }
    }

    private func footerSecondaryButton(
        _ title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(BrandTheme.muted)
                .padding(.vertical, 8)
                .padding(.horizontal, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var progressDots: some View {
        HStack(spacing: 10) {
            ForEach(OnboardingStep.allCases, id: \.rawValue) { step in
                let isCurrent = step == viewModel.model.step
                let isPast = step.rawValue < viewModel.model.step.rawValue
                Capsule()
                    .fill(
                        isCurrent
                            ? BrandTheme.copper
                            : (isPast ? BrandTheme.emerald : Color.white.opacity(0.18))
                    )
                    .frame(width: isCurrent ? 22 : 7, height: 7)
                    .animation(.spring(response: 0.3, dampingFraction: 0.75), value: viewModel.model.step)
            }
        }
    }

    @ViewBuilder
    private var rightFooterAction: some View {
        switch viewModel.model.step {
        case .welcome:
            onboardingPrimaryButton(copy.getStartedButton) {
                PostHogClient.shared.capture(.onboardingStarted)
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.advance()
                }
            }
        case .trial:
            if TrialLicenseStore.shared.runtimeState.isUsable {
                onboardingPrimaryButton(copy.continueButton) {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        viewModel.model.advance()
                    }
                }
            } else {
                EmptyView()
            }
        case .permissions:
            if viewModel.model.permissions.allGranted {
                onboardingPrimaryButton(copy.continueButton) {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        viewModel.model.advance()
                    }
                }
            } else {
                Text(copy.enabledCountText(viewModel.model.permissions.grantedCount))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(BrandTheme.muted)
            }
        case .pairing:
            onboardingPrimaryButton(
                viewModel.model.pairedDeviceName != nil ? copy.continueButton : copy.nextButton
            ) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.advance()
                }
            }
        case .superpowers:
            onboardingPrimaryButton(copy.almostDoneButton) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.advance()
                }
            }
        case .ready:
            onboardingPrimaryButton(copy.openControlCenterButton) {
                PostHogClient.shared.capture(.onboardingCompleted)
                viewModel.finishAndOpenControlCenter()
            }
        }
    }

    private func onboardingPrimaryButton(
        _ title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(BrandTheme.onCopper)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(
                    Capsule().fill(BrandTheme.warmCopperGradient)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct OnboardingBottomWave: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.height * 0.65))
        path.addCurve(
            to: CGPoint(x: rect.width * 0.5, y: rect.height * 0.25),
            control1: CGPoint(x: rect.width * 0.18, y: rect.height * 0.1),
            control2: CGPoint(x: rect.width * 0.34, y: rect.height * 0.85)
        )
        path.addCurve(
            to: CGPoint(x: rect.width, y: rect.height * 0.55),
            control1: CGPoint(x: rect.width * 0.68, y: rect.height * 0.05),
            control2: CGPoint(x: rect.width * 0.85, y: rect.height * 0.8)
        )
        return path
    }
}
