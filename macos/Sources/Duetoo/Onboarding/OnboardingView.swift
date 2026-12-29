import DuetooCore
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var viewModel: OnboardingViewModel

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

    @ViewBuilder
    private var stepContent: some View {
        switch viewModel.model.step {
        case .welcome:
            OnboardingWelcomeStep()
        case .permissions:
            OnboardingPermissionsStep(
                permissions: viewModel.model.permissions,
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
                onOpenPairingPanel: { viewModel.openPairingPanel() }
            )
        case .superpowers:
            OnboardingSuperpowersStep()
        case .ready:
            OnboardingReadyStep()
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
                .frame(width: 180, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var leftFooterAction: some View {
        switch viewModel.model.step {
        case .welcome:
            footerSecondaryButton("Skip setup") {
                viewModel.dismissForLater()
            }
        case .permissions:
            footerSecondaryButton("Set up later") {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.skipPermissions()
                }
            }
        case .pairing:
            footerSecondaryButton("Skip for now") {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.skipPairing()
                }
            }
        case .superpowers, .ready:
            footerSecondaryButton("Back") {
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
            onboardingPrimaryButton("Get Started") {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.advance()
                }
            }
        case .permissions:
            if viewModel.model.permissions.allGranted {
                onboardingPrimaryButton("Continue") {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        viewModel.model.advance()
                    }
                }
            } else {
                Text("\(viewModel.model.permissions.grantedCount) of 2 enabled")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(BrandTheme.muted)
            }
        case .pairing:
            onboardingPrimaryButton(
                viewModel.model.pairedDeviceName != nil ? "Continue" : "Next"
            ) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.advance()
                }
            }
        case .superpowers:
            onboardingPrimaryButton("Almost Done") {
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.model.advance()
                }
            }
        case .ready:
            onboardingPrimaryButton("Open Control Center") {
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
