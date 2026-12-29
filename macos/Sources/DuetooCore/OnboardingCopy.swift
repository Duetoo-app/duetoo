import Foundation

/// Spec 050 — Superpower card item displayed in Onboarding Step 4.
public struct OnboardingPowerCard: Equatable, Sendable {
    public let icon: String
    public let title: String
    public let detail: String

    public init(icon: String, title: String, detail: String) {
        self.icon = icon
        self.title = title
        self.detail = detail
    }
}

/// Spec 050 — Bilingual AR/EN copy for the macOS Onboarding Wizard and Control Center settings.
public struct OnboardingCopy: Equatable, Sendable {
    public let language: AppLanguage

    public init(language: AppLanguage) {
        self.language = language
    }

    private var isAr: Bool { language == .arabic }

    // MARK: - Welcome (Step 1)
    public var welcomeEyebrow: String {
        isAr ? "ماك + أندرويد · مساحة عمل واحدة" : "MAC + ANDROID · ONE WORKSPACE"
    }
    public var welcomeTitleLine1: String {
        isAr ? "تابلت الأندرويد بتاعك." : "Your Android tablet."
    }
    public var welcomeTitleLine2: String {
        isAr ? "بقى شاشة تانية للماك." : "Now a Mac display."
    }
    public var welcomeSubtitle: String {
        isAr
            ? "مدّ شاشة الماك، اسحب الملفات، شارك الماوس، واتحكّم في جهاز الأندرويد — محليًا 100% على الواي فاي أو USB-C."
            : "Extend your Mac screen, drop files, share your mouse, " +
                "and control your Android device — 100% local over Wi-Fi or USB-C."
    }
    public var trustZeroCloud: String { isAr ? "بدون سحابة" : "Zero Cloud" }
    public var trustWifiUsb: String { isAr ? "Wi-Fi و USB-C" : "Wi-Fi & USB-C" }
    public var trustNoGms: String { isAr ? "بدون خدمات جوجل" : "No Google Services" }
    public var macLabel: String { isAr ? "الماك" : "Mac" }
    public var androidLabel: String { isAr ? "أندرويد" : "Android" }

    // MARK: - Permissions (Step 2)
    public var permissionsTitleLine1: String {
        isAr ? "مفتاحين بس،" : "Two switches,"
    }
    public var permissionsTitleLine2: String {
        isAr ? "ونبدأ الاتصال." : "then you connect."
    }
    public var permissionsSubtitle: String {
        isAr
            ? "الماك بيسأل مرة واحدة. هننقل للخطوة اللي بعدها أوتوماتيك أول ما المفتاحين يشتغلوا."
            : "macOS asks once. The next step opens automatically " +
                "as soon as both switches are on."
    }
    public var permissionOnBadge: String { isAr ? "مفعّل" : "On" }
    public var openSystemSettingsButton: String {
        isAr ? "افتح إعدادات النظام" : "Open System Settings"
    }

    public func permissionTitle(_ kind: OnboardingPermissionKind) -> String {
        switch kind {
        case .screenRecording:
            return isAr ? "تسجيل الشاشة (Screen Recording)" : kind.title
        case .accessibility:
            return isAr ? "إمكانية الوصول (Accessibility)" : kind.title
        }
    }

    public func permissionExplanation(_ kind: OnboardingPermissionKind) -> String {
        switch kind {
        case .screenRecording:
            return isAr
                ? "علشان نمدّ شاشة الماك على تابلت أو موبايل الأندرويد."
                : kind.explanation
        case .accessibility:
            return isAr
                ? "علشان اللمس والقلم والماوس المشترك يتحكموا في الماك."
                : kind.explanation
        }
    }

    public func permissionBreadcrumb(_ kind: OnboardingPermissionKind) -> String {
        kind.settingsBreadcrumb
    }

    public func permissionTip(_ kind: OnboardingPermissionKind) -> String? {
        switch kind {
        case .screenRecording:
            return nil
        case .accessibility:
            return isAr
                ? "لو macOS سألك \"Choose Apps\"، اضغط Override System Protections " +
                    "علشان اللمس والماوس يشتغلوا على كل النوافذ."
                : kind.settingsTip
        }
    }

    public func enabledCountText(_ count: Int) -> String {
        isAr ? "\(count) من 2 مفعّلين" : "\(count) of 2 enabled"
    }

    // MARK: - Pairing (Step 3)
    public var pairingEyebrow: String {
        isAr ? "اربط أول جهاز" : "PAIR YOUR FIRST DEVICE"
    }
    public var pairingTitle: String {
        isAr ? "اتّصل في ثواني." : "Connect in seconds."
    }
    public var pairingSubtitle: String {
        isAr
            ? "افتح Duetoo على تابلت أو موبايل الأندرويد (شغال على Samsung و Xiaomi و Lenovo و Huawei بدون خدمات جوجل)."
            : "Open Duetoo on your Android tablet or phone (works on " +
                "Samsung, Xiaomi, Lenovo, and Huawei without Google Services)."
    }

    public func pairingModeLabel(_ mode: OnboardingPairingMode) -> String {
        switch mode {
        case .wifi: return isAr ? "واي فاي (QR / كود)" : mode.label
        case .usbCable: return isAr ? "كابل USB-C" : mode.label
        }
    }

    public func pairingSteps(for mode: OnboardingPairingMode) -> [String] {
        switch mode {
        case .wifi:
            return isAr
                ? [
                    "اتأكد إن الجهازين على نفس شبكة الواي فاي.",
                    "اضغط «ابدأ الاقتران» علشان يظهر كود QR أو رمز من 6 أرقام.",
                    "امسحه من جهاز الأندرويد — اتصال محلي مشفّر بدون حساب."
                ]
                : [
                    "Make sure both devices are on the same Wi-Fi.",
                    "Click Start Pairing to display a local QR code or 6-digit code.",
                    "Scan from your Android device — encrypted locally, no account."
                ]
        case .usbCable:
            return isAr
                ? [
                    "وصّل تابلت الأندرويد بالماك بكابل USB-C.",
                    "فعّل USB Debugging مرة واحدة على الأندرويد لأقل زمن استجابة.",
                    "افتح Duetoo على الأندرويد — بيتصل أوتوماتيك عبر الكابل."
                ]
                : [
                    "Plug your Android tablet into your Mac with a USB-C cable.",
                    "Enable USB Debugging once on Android for ultra-low latency.",
                    "Open Duetoo on Android — it connects automatically over USB."
                ]
        }
    }

    public var connectedTitle: String { isAr ? "تم الاتصال!" : "Connected!" }
    public var readyWifiLabel: String {
        isAr ? "جاهز للاقتران عبر الواي فاي" : "Ready to pair over Wi-Fi"
    }
    public var readyUsbLabel: String {
        isAr ? "جاهز للاتصال عبر USB-C" : "Ready for USB-C"
    }
    public var startPairingButton: String {
        isAr ? "ابدأ الاقتران (QR / كود)" : "Start Pairing (QR / Code)"
    }

    // MARK: - Superpowers (Step 4)
    public var superpowersEyebrow: String {
        isAr ? "أكتر من مجرد شاشة تانية" : "MORE THAN A SECOND SCREEN"
    }
    public var superpowersTitle: String {
        isAr
            ? "كل اللي الماك والأندرويد يقدروا يعملوه سوا دلوقتي."
            : "Everything your Mac & Android can now do together."
    }
    public var superpowersTrustFooter: String {
        isAr
            ? "محلي 100% · مشفّر بالكامل · بدون حسابات سحابية"
            : "100% Local · End-to-End Encrypted · Zero Cloud Accounts"
    }

    public var powerCards: [OnboardingPowerCard] {
        if isAr {
            return [
                OnboardingPowerCard(
                    icon: "display.2",
                    title: "شاشة ممتدة حقيقية",
                    detail: "مدّ سطح مكتب الماك على تابلت الأندرويد عبر الواي فاي أو كابل USB-C."
                ),
                OnboardingPowerCard(
                    icon: "iphone.and.arrow.forward",
                    title: "عرض والتحكم في الأندرويد",
                    detail: "افتح شاشة موبايلك أو تابلتك في نافذة عائمة على الماك واتحكم فيها بالكيبورد والماوس."
                ),
                OnboardingPowerCard(
                    icon: "arrow.up.arrow.down.circle",
                    title: "نقل الملفات والحافظة المشتركة",
                    detail: "اسحب الملفات وانسخ والصق النصوص بين الجهازين مباشرة على شبكتك المحلية."
                ),
                OnboardingPowerCard(
                    icon: "cursorarrow.motionlines",
                    title: "كيبورد وماوس واحد",
                    detail: "عدّي بمؤشر الماك على التابلت واكتب بسلاسة كأنهم جهاز واحد."
                )
            ]
        }
        return [
            OnboardingPowerCard(
                icon: "display.2",
                title: "True Extended Display",
                detail: "Expand your macOS desktop onto your Android tablet over Wi-Fi or USB-C."
            ),
            OnboardingPowerCard(
                icon: "iphone.and.arrow.forward",
                title: "Reverse Cast & Control",
                detail: "View and control your Android screen in a floating Mac window."
            ),
            OnboardingPowerCard(
                icon: "arrow.up.arrow.down.circle",
                title: "File Drop & Shared Clipboard",
                detail: "Drag files and copy-paste text across devices directly over local LAN."
            ),
            OnboardingPowerCard(
                icon: "cursorarrow.motionlines",
                title: "Shared Keyboard & Mouse",
                detail: "Glide your Mac cursor right onto your tablet and type seamlessly."
            )
        ]
    }

    // MARK: - Ready (Step 5)
    public var readyTitle: String { isAr ? "كل حاجة جاهزة." : "You’re all set." }
    public var readySubtitle: String {
        isAr
            ? "Duetoo بيعيش بهدوء في شريط القوائم فوق (Menu Bar). اضغط على أيقونته في أي وقت أو ⌘O لفتح مركز التحكم."
            : "Duetoo lives quietly in your macOS Menu Bar. " +
                "Click its icon anytime or press ⌘O to open Control Center."
    }
    public var menuBarLabel: String { isAr ? "شريط القوائم" : "Menu Bar" }

    // MARK: - Footer Navigation & Settings
    public var setUpLaterButton: String { isAr ? "إعداد لاحقًا" : "Set up later" }
    public var skipForNowButton: String { isAr ? "تخطّي الآن" : "Skip for now" }
    public var backButton: String { isAr ? "رجوع" : "Back" }
    public var getStartedButton: String { isAr ? "ابدأ الآن" : "Get Started" }
    public var continueButton: String { isAr ? "متابعة" : "Continue" }
    public var nextButton: String { isAr ? "التالي" : "Next" }
    public var almostDoneButton: String { isAr ? "الخطوة الأخيرة" : "Almost Done" }
    public var openControlCenterButton: String {
        isAr ? "افتح مركز التحكم" : "Open Control Center"
    }
    public var languageSettingTitle: String { isAr ? "لغة التطبيق" : "App Language" }
    public var languageSettingSubtitle: String {
        isAr ? "بدّل فورًا بين العربية والإنجليزية" : "Switch instantly between English and Arabic"
    }
    public var welcomeGuideButton: String { isAr ? "دليل الترحيب" : "Welcome Guide" }
    public var setupPermissionsButton: String { isAr ? "إعداد الصلاحيات" : "Setup Permissions" }
}
