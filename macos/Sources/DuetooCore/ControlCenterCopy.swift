import Foundation

/// Spec 050 — Bilingual AR/EN copy for the macOS Control Center (Sidebar, Displays, Devices, File Drop, Clipboard, Settings).
public struct ControlCenterCopy: Equatable, Sendable {
    public let language: AppLanguage

    public init(language: AppLanguage) {
        self.language = language
    }

    private var isAr: Bool { language == .arabic }

    // MARK: - Sidebar Tabs
    public func tabTitle(_ tab: ControlCenterTab) -> String {
        switch tab {
        case .displays: return isAr ? "الشاشات" : "Displays"
        case .devices: return isAr ? "الأجهزة" : "Devices"
        case .fileDrop: return isAr ? "نقل الملفات" : "File Drop"
        case .clipboard: return isAr ? "الحافظة" : "Clipboard"
        case .settings: return isAr ? "الإعدادات" : "Settings"
        }
    }

    // MARK: - Displays Tab
    public var displaysTitle: String { isAr ? "الشاشات" : "Displays" }
    public var displayModeTitle: String { isAr ? "وضع الشاشة" : "Display Mode" }
    public var displayModeSubtitle: String {
        isAr ? "أضف تابلت الأندرويد كشاشة ماك إضافية" : "Add Android tablet as an extra desktop screen"
    }
    public var sharpnessTitle: String { isAr ? "الوضوح و HEVC" : "Sharpness & HEVC" }
    public var sharpnessFooterOn: String {
        isAr ? "الضغط المحسّن للفيديو مفعّل" : "Optimized video encoding enabled"
    }
    public var sharpnessFooterOff: String {
        isAr ? "الضغط المتوازن مفعّل" : "Balanced encoding active"
    }
    public var sharedClipboardTitle: String { isAr ? "الحافظة المشتركة" : "Shared Clipboard" }
    public var sharedClipboardSubtitle: String {
        isAr ? "انسخ النص على جهاز والزقه فورًا على التاني" : "Copy text and images on one device, paste on the other"
    }
    public var fileDropTitle: String { isAr ? "نقل الملفات" : "File Drop" }
    public var fileDropSubtitle: String {
        isAr ? "اسحب وأفلت الملفات بين الماك والأندرويد" : "Drag & drop files between Mac and Android"
    }
    public var notificationsTitle: String { isAr ? "إشعارات الأندرويد" : "Android Notifications" }
    public var notificationsSubtitle: String {
        isAr
            ? "اعرض إشعارات موبايلك مباشرة في مركز إشعارات الماك"
            : "See mobile alerts directly in macOS Notification Center"
    }
    public var zeroTapTitle: String { isAr ? "اتصال تلقائي فوري" : "Zero-Tap Auto-Connect" }
    public var zeroTapSubtitle: String {
        isAr ? "الأجهزة الموثوقة تتصل تلقائيًا فورًا" : "Trusted devices reconnect instantly"
    }

    // MARK: - Devices Tab
    public var devicesTitle: String { isAr ? "الأجهزة" : "Devices" }
    public var devicesSubtitle: String {
        isAr ? "إدارة الأجهزة المقترنة والتفاعل الفوري معها" : "Manage paired hardware and instant interactions"
    }
    public var pairDeviceButton: String { isAr ? "اقتران جهاز" : "Pair Device" }
    public func pairingCountdown(_ seconds: UInt64) -> String {
        isAr ? "جاري الاقتران (\(seconds)ث)" : "Pairing (\(seconds)s)"
    }
    public var useAsWebcamMenu: String { isAr ? "استخدام ككاميرا ويب" : "Use as Webcam" }
    public var requestNotificationsMenu: String {
        isAr ? "طلب صلاحية الإشعارات" : "Request Notification Access"
    }
    public var switchToViewOnlyMenu: String {
        isAr ? "التحويل للعرض فقط" : "Switch to View Only"
    }
    public var allowTouchControlMenu: String {
        isAr ? "السماح باللمس والتحكم" : "Allow Touch & Input Control"
    }
    public var showPairingQrMenu: String { isAr ? "عرض كود QR للاقتران" : "Show Pairing QR Code" }
    public var disconnectMenu: String { isAr ? "قطع الاتصال" : "Disconnect" }
    public var forgetDeviceMenu: String { isAr ? "إلغاء اقتران الجهاز" : "Forget Device" }
    public var otherPairedDevicesHeader: String {
        isAr ? "أجهزة مقترنة أخرى" : "Other Paired Devices"
    }
    public var readyToConnectSubtitle: String {
        isAr ? "جاهز للاتصال · اضغط للتنبيه" : "Ready to connect · Tap to wake"
    }
    public var inspectButton: String { isAr ? "عرض" : "Inspect" }
    public var connectButton: String { isAr ? "اتصال" : "Connect" }
    public var noPairedDevicesTitle: String {
        isAr ? "لا توجد أجهزة مقترنة بعد" : "No paired devices yet"
    }
    public var noPairedDevicesBody: String {
        isAr
            ? "وصّل تابلت أو موبايل الأندرويد عبر USB-C أو Wi-Fi واضغط «+ اقتران جهاز» لربطه بالماك."
            : "Connect your Android tablet or phone over USB-C or Wi-Fi " +
                "and click + Pair Device to link it with your Mac."
    }
    public var showQrCodeButton: String { isAr ? "عرض كود QR" : "Show QR Code" }

    // MARK: - File Drop Tab
    public var fileDropTabSubtitle: String {
        isAr
            ? "اسحب الملفات على جهاز متصل أو اختر ملفات للإرسال"
            : "Drag & drop files onto a connected device or choose files to send"
    }
    public var noFileDropTargetsTitle: String {
        isAr ? "لا توجد أجهزة متاحة لنقل الملفات" : "No File Drop targets available"
    }
    public var noFileDropTargetsBody: String {
        isAr
            ? "وصّل جهاز يدعم نقل الملفات وتأكد من تفعيل الملفات لنقلها بين الماك والأندرويد."
            : "Connect a device that supports File Drop and keep Files enabled " +
                "to transfer files between Mac and Android."
    }
    public var chooseFilesButton: String { isAr ? "اختر ملفات…" : "Choose Files…" }
    public func releaseToSend(_ title: String) -> String {
        isAr ? "أفلت للإرسال إلى \(title)" : "Release to send to \(title)"
    }
    public var dropFilesHereHint: String {
        isAr ? "أسقط الملفات في أي مكان على هذا الكارت" : "Drop files anywhere on this card"
    }
    public var enableFileDropHint: String {
        isAr ? "فعّل نقل الملفات لهذا الجهاز لإرسال الملفات" : "Enable File Drop for this device to send files"
    }

    // MARK: - Clipboard Tab
    public var clipboardTitle: String { isAr ? "الحافظة" : "Clipboard" }
    public var clipboardSubtitle: String {
        isAr
            ? "تحكّم في اتجاه مشاركة الحافظة المشفرة لكل جهاز موثوق"
            : "Control encrypted clipboard sharing direction per trusted device"
    }
    public var pauseClipboardTitle: String { isAr ? "إيقاف مزامنة الحافظة مؤقتًا" : "Pause Clipboard Sync" }
    public var pauseClipboardSubtitle: String {
        isAr
            ? "أوقف إرسال واستقبال نصوص الحافظة مؤقتًا لكل الأجهزة"
            : "Temporarily stop sending and receiving clipboard text across all devices"
    }
    public var perDeviceClipboardHeader: String {
        isAr ? "اتجاه الحافظة لكل جهاز" : "Per-Device Clipboard Direction"
    }
    public var clipboardEmptyState: String {
        isAr ? "اقترن أو وصّل جهازًا لضبط مزامنة الحافظة." : "Pair or connect a device to configure clipboard sync."
    }

    // MARK: - Settings Tab
    public var settingsTitle: String { isAr ? "الإعدادات" : "Settings" }
    public var settingsSubtitle: String {
        isAr
            ? "جودة البث، الصلاحيات، اللغة، وتفضيلات الماك"
            : "Stream quality, permissions, diagnostics, and host preferences"
    }
    public var qualityPresetTitle: String { isAr ? "جودة البث" : "Stream Quality Preset" }
    public var qualityPresetSubtitle: String {
        isAr
            ? "تُطبّق عند بدء البث القادم. وضع Sharp يستهدف دقة HiDPI حتى 3840px بسرعة 60 FPS."
            : "Applies on next stream start. Sharp targets native HiDPI up to 3840px at 60 FPS."
    }
    public var autoStartDisplayTitle: String {
        isAr ? "تشغيل الشاشة تلقائيًا عند الاتصال" : "Auto-start display on connect"
    }
    public var autoStartDisplaySubtitle: String {
        isAr
            ? "افتح شاشة وهمية تلقائيًا عند اتصال أو إعادة اتصال أي جهاز"
            : "Automatically launch a virtual display when a device connects or reconnects"
    }
    public var latencyProbeTitle: String { isAr ? "قياس زمن الاستجابة (تشخيص)" : "Latency Probe (Diagnostics)" }
    public var latencyProbeSubtitle: String {
        isAr
            ? "قياس زمن الاستجابة الفعلي للبث لأغراض الاختبار والتشخيص"
            : "Measure end-to-end stream latency for QA and diagnostics"
    }
    public var macPermissionsTitle: String { isAr ? "صلاحيات macOS" : "macOS Permissions" }
    public var macPermissionsGranted: String {
        isAr ? "صلاحيتا تسجيل الشاشة وإمكانية الوصول مفعّلتان" : "Screen Recording & Accessibility granted"
    }
    public var macPermissionsNeeded: String {
        isAr ? "مطلوب تفعيل تسجيل الشاشة أو إمكانية الوصول" : "Screen Recording or Accessibility permission needed"
    }
    public var hostEndpointTitle: String { isAr ? "عنوان المضيف (Host)" : "Host Endpoint" }
    public var listeningPortFallback: String {
        isAr ? "يستمع على المنفذ 7100" : "Listening on port 7100"
    }
    public var aboutDuetooButton: String { isAr ? "عن Duetoo" : "About Duetoo" }
    public var quitDuetooButton: String { isAr ? "إنهاء Duetoo" : "Quit Duetoo" }
}
