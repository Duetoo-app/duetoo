import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "./types";

const { versions, pricing } = siteConfig;

export const arDictionary: SiteDictionary = {
  locale: "ar",
  seo: {
    title: "duetoo — حوّل أي تابلت أندرويد إلى شاشة ثانية للماك ببساطة",
    description:
      "وصّل ماك بوك بأي تابلت أندرويد (هواوي MatePad، سامسونج Galaxy Tab، شاومي أو لينوفو) عبر Wi-Fi أو سلك USB. شاشة ممتدة 60fps، تحكم بالتابلت من الماك، ونقل ملفات بالسحب — شراء مرة واحدة بدون اشتراكات إجبارية.",
    ogTitle: "duetoo — ماك بوك ↔ أي تابلت أندرويد",
    ogDescription:
      "مكتب واحد وشاشتين: مدّد شاشة الماك للتابلت، اتحكّم في الأندرويد من الماك، وانقل ملفاتك بالسحب بدون اشتراكات.",
  },
  nav: {
    demo: "جرّب بنفسك",
    features: "كيف يشتغل؟",
    compare: "المقارنة",
    pricing: "السعر",
    beta: "البيتا",
    cta: "احجز نسختك",
    switchLangLabel: "EN",
    switchLangHref: "/en",
  },
  hero: {
    badge: "ماك بوك ↔ أي تابلت أو موبايل أندرويد · محلي بدون اشتراك",
    headline: "معاك ماك وأندرويد؟",
    headlineAccent: "أخيرًا بقوا جهاز واحد.",
    subheadline:
      "شاشة ماك تانية على تابلت الأندرويد، تحكم كامل في موبايلك جوّه الماك، ماوس مشترك، وسحب ملفات فوري — على الواي فاي أو USB-C ومن غير حساب سحابي ولا اشتراك شهري.",
    primaryCta: `عرض المؤسسين — Pro $${pricing.founderPrice}`,
    secondaryCta: "جرّب المحاكاة التفاعلية",
    trustLine: `يدعم macOS ${versions.macos.minVersion}+ · أندرويد ${versions.android.minVersion}+ · يشتغل على هواوي MatePad بدون خدمات قوقل`,
    clips: {
      reel: "شوف الفكرة في ١٠ ثواني",
      extend: "١. تمديد شاشة الماك",
      reverseDrop: "٢. التحكم بالأندرويد ونقل الملفات",
    },
    quickSteps: [
      {
        step: "01",
        title: "افتح التطبيق على الجهازين",
        detail: "تطبيق خفيف في شريط الماك + تطبيق استقبال مجاني للتابلت (متجر Play أو APK مباشر لهواوي).",
      },
      {
        step: "02",
        title: "وصّل بالواي فاي أو سلك USB",
        detail: "امسح كود QR في ثانية عبر الـ Wi-Fi، أو وصّل سلك USB-C لأداء 60fps بدون أي تأخير.",
      },
      {
        step: "03",
        title: "اشتغل على شاشتين كأنهم جهاز واحد",
        detail: "مدّد شاشة الماك، افتح شاشة الأندرويد جوّه الماك، واسحب ملفاتك في الاتجاهين.",
      },
    ],
  },
  demo: {
    eyebrow: "محاكاة تفاعلية",
    title: "جرّب الأوضاع الثلاثة بإيدك الآن.",
    subtitle:
      "اضغط على أي وضع وشوف ببساطة إزاي الماك وتابلت الأندرويد بيشتغلوا مع بعض.",
    macLabel: "MacBook Pro · الماك",
    tabletLabel: "تابلت أندرويد · MatePad / Galaxy Tab",
    connectionPill: "اتصال محلي مشفّر · 60 إطار/ثانية",
    modes: {
      extend: {
        tab: "تمديد الشاشة",
        badge: "شاشة ماك إضافية",
        caption:
          "يتحول تابلت الأندرويد لشاشة ماك ثانية حقيقية. اسحب أي برنامج أو ملف مفتوح من الماك ليكمل معاك على التابلت.",
        actionButton: "اسحب النافذة للتابلت",
        activeStateLabel: "تمديد شاشة الماك مفعّل",
      },
      reverse: {
        tab: "شاشة الأندرويد على الماك",
        badge: "تحكّم من الماك مباشرة",
        caption:
          "افتح شاشة موبايلك أو التابلت في نافذة أنيقة على الماك، وردّ واكتب مباشرة من كيبورد وماوس الماك.",
        actionButton: "اكتب ردًا من كيبورد الماك",
        activeStateLabel: "نافذة عائمة على الماك",
      },
      filedrop: {
        tab: "نقل الملفات بالسحب",
        badge: "إرسال محلي فوري",
        caption:
          "ارمِ أي صورة أو ملف PDF من سطح مكتب الماك ليوصل فورًا للتابلت داخل مجلد Downloads/Duetoo بدون إنترنت.",
        actionButton: "أرسل ملف تجريبي",
        activeStateLabel: "تم الحفظ في Downloads/Duetoo",
      },
    },
    mockUi: {
      macWindowTitle: "مساحة العمل — macOS",
      macCodeTitle: "Project_Slides.pdf",
      tabletReadyLabel: "سطح مكتب ماك ممتد · 2560×1600 HiDPI",
      reverseWindowTitle: "Duetoo — شاشة الأندرويد",
      reverseChromeHint: "شريط علوي يختفي تلقائيًا",
      reverseReplyPlaceholder: "اكتب مباشرة من كيبورد الماك…",
      reverseReplySent: "تم الإرسال من كيبورد الماك ✓",
      fileName: "Architecture_Deck_v3.pdf",
      fileSize: "18.4 MB",
      fileDropPrompt: "اضغط لإرسال الملف محليًا في ثانية",
      fileSavedToastTitle: "وصل الملف فورًا",
      fileSavedToastPath: "حُفظ في Downloads/Duetoo",
    },
  },
  features: {
    eyebrow: "الفكرة بكل بساطة",
    title: "مكتب واحد. شاشتين. بدون أي تعقيد.",
    subtitle:
      "كل اللي كان نفسك فيه بين الماك وتابلت الأندرويد في أداة واحدة خفيفة.",
    items: [
      {
        id: "extend",
        tag: "بالواي فاي أو سلك USB",
        title: "حوّل التابلت لشاشة ماك ثانية (Extend)",
        description:
          "استخدم Huawei MatePad أو Samsung Galaxy Tab أو Xiaomi أو Lenovo كشاشة ثانية سلسة 60fps للماك — لاسلكيًا أو بسلك USB-C.",
      },
      {
        id: "reverse",
        tag: "تحكّم بدون ما تسيب الماك",
        title: "اعرض وتحكّم في الأندرويد من الماك (Reverse Cast)",
        description:
          "شاشة موبايلك أو التابلت تظهر في نافذة عائمة على الماك عشان ترد وتتحكم بالماوس والكيبورد من غير ما تمسك التابلت.",
      },
      {
        id: "filedrop",
        tag: "بدون سحابة أو كابلات",
        title: "اسحب وارمِ ملفاتك بين الجهازين",
        description:
          "اسحب الصور وملفات الـ PDF من الماك للأندرويد (والعكس) في ثواني. بتتحفظ تلقائيًا في Downloads/Duetoo بدون رفع لأي سيرفر.",
      },
      {
        id: "license",
        tag: "شراء مرة واحدة · ملكك للأبد",
        title: "بدون حسابات. وبدون اشتراكات إجبارية.",
        description:
          "تطبيق الأندرويد مجاني تمامًا، ومفتاح التفعيل يشتغل على جهازين ماك شخصيين. اشتري مرة واحدة واستخدم نسختك للأبد — ويعمل Offline بالكامل بعد التفعيل.",
      },
    ],
  },
  comparison: {
    eyebrow: "مقارنة صريحة",
    title: "ليه بنينا duetoo؟",
    subtitle:
      "نظرة واضحة وسريعة لما يكون مكتبك فيه ماك بوك وتابلت أندرويد.",
    columns: {
      feature: "الميزة",
      sidecar: "Apple Sidecar",
      phoneLink: "Microsoft Phone Link",
      ecosystems: "أنظمة الشركات (هواوي / سامسونج / شاومي)",
      duetoo: "duetoo",
    },
    rows: [
      {
        feature: "يشتغل على الماك (macOS)",
        sidecar: { status: "yes", text: "مدمج في الماك" },
        phoneLink: { status: "no", text: "ويندوز فقط" },
        ecosystems: { status: "no", text: "لابتوبات ويندوز فقط" },
        duetoo: { status: "yes", text: `تطبيق ماك أصلي (macOS ${versions.macos.minVersion}+)` },
      },
      {
        feature: "يشتغل مع تابلت أندرويد",
        sidecar: { status: "no", text: "آيباد فقط" },
        phoneLink: { status: "partial", text: "أجهزة محدودة" },
        ecosystems: { status: "partial", text: "يشترط لابتوب نفس الشركة" },
        duetoo: { status: "yes", text: "أي أندرويد 8.0+ و HarmonyOS" },
      },
      {
        feature: "تمديد شاشة حقيقي (Extend)",
        sidecar: { status: "yes", text: "نعم (للآيباد فقط)" },
        phoneLink: { status: "no", text: "عرض تطبيقات فقط" },
        ecosystems: { status: "yes", text: "محصور بلابتوب الشركة" },
        duetoo: { status: "yes", text: "60fps HiDPI (واي فاي و USB)" },
      },
      {
        feature: "تحكّم بالأندرويد من الماك",
        sidecar: { status: "no", text: "غير مدعوم" },
        phoneLink: { status: "partial", text: "ويندوز فقط" },
        ecosystems: { status: "partial", text: "محصور بلابتوب الشركة" },
        duetoo: { status: "yes", text: "نافذة عائمة على الماك مع تحكم" },
      },
      {
        feature: "نقل ملفات بالسحب والإفلات",
        sidecar: { status: "partial", text: "AirDrop (آبل فقط)" },
        phoneLink: { status: "partial", text: "ويندوز فقط" },
        ecosystems: { status: "partial", text: "نفس الماركة فقط" },
        duetoo: { status: "yes", text: "مباشر ومحلي Mac ⇄ Android" },
      },
      {
        feature: "بدون إجبار على حساب واحد",
        sidecar: { status: "no", text: "يشترط نفس حساب Apple ID" },
        phoneLink: { status: "no", text: "يشترط حساب مايكروسوفت" },
        ecosystems: { status: "no", text: "يشترط حساب الشركة" },
        duetoo: { status: "yes", text: "محلي 100% · بدون حسابات" },
      },
      {
        feature: "التكلفة",
        sidecar: { status: "yes", text: "مجاني (يشترط شراء آيباد)" },
        phoneLink: { status: "yes", text: "مجاني (يشترط ويندوز)" },
        ecosystems: { status: "no", text: "يشترط شراء لابتوب الشركة" },
        duetoo: { status: "yes", text: `شراء مرة واحدة · تبدأ من $${pricing.standardPrice} (عرض المؤسسين Pro $${pricing.founderPrice})` },
      },
    ],
    candidNote:
      "عندك ماك حديث + آيباد على نفس حساب Apple ID؟ ميزة Apple Sidecar المجانية ممتازة لك أصلًا. بنينا duetoo لكل مستخدم جمع بين الماك وتابلت أندرويد وتجاهلته آبل ومايكروسوفت.",
  },
  pricing: {
    eyebrow: "البيتا المفتوحة وتسعير واضح وعادل",
    title: "60 يوم مجانًا. وبعدها $2/شهر أو امتلكه للأبد.",
    subtitle:
      "ابدأ بـ 60 يوم استخدام مجاني بالكامل (بدون بطاقة بنكية، شامل كل ميزات Pro وأي تحديثات جديدة) لأول 1,000 مستخدم. وبعد الـ 60 يوم، اختار بين اشتراك ميكرو بـ $2/شهر أو رخصة المؤسسين دفعة واحدة.",
    offerBadge: "البيتا المفتوحة — أول 1,000 مستخدم",
    planName: "باقة Pro · رخصة المؤسسين",
    oneTimeLabel: "دفعة واحدة فقط · التحديثات مجانية حتى إطلاق نسخة Windows",
    regularPricePrefix: "السعر الرسمي",
    scarcityZeroSold: `حصري لأول ${pricing.betaUserCap.toLocaleString()} مستخدم في البيتا المفتوحة`,
    scarcityWithSold: `تم حجز ${pricing.soldCount} من أصل ${pricing.founderCap} رخصة مؤسسين · متبقي ${pricing.remainingCount}`,
    ctaWaitlist: `احجز Pro للمؤسسين — $${pricing.founderPrice}`,
    ctaBuyNow: `احصل على Pro للمؤسسين — $${pricing.founderPrice}`,
    paymentMethodsHint: "البطاقات · Apple Pay · بطاقة STC Pay · إنستاباي InstaPay · PayPal",
    modelNote:
      "جرّب كل الميزات مجانًا لمدة 60 يوم بدون أي بطاقة بنكية. وبعد انتهاء الـ 60 يوم تختار بنفسك الخطة المناسبة لك — بدون أي خصم تلقائي أو مفاجآت.",
    tiers: [
      {
        id: "standard",
        name: "الاشتراك الميكرو السنوي",
        tagline: "كل ميزات Pro وكل التحديثات بأقل من تمن كوباية قهوة في الشهر.",
        priceNote: `تُدفع $${pricing.annualBilledPrice}/سنة (أو $${pricing.monthlyPrice}/شهر شهريًا)`,
        renewalNote: "يبدأ فقط بعد انتهاء الـ 60 يوم المجانية · إلغاء في أي وقت",
        features: [
          "كل ميزات Pro وأي تحديثات جديدة تنزل تلقائيًا",
          "تمديد وعكس شاشة الماك 60fps (Wi-Fi + USB-C)",
          "Reverse Cast + الحافظة المشتركة + سحب الملفات",
          "جهازين ماك + تابلتات أندرويد شخصية بلا حدود",
          "يعمل على هواوي MatePad بدون خدمات قوقل",
        ],
        cta: `احجز باقة $${pricing.annualMonthlyPrice}/شهر`,
      },
      {
        id: "pro",
        name: "رخصة المؤسسين (مدى الحياة)",
        badge: `حصري للبيتا · $${pricing.founderPrice} (بدل $${pricing.proPrice})`,
        tagline: "تفضّل تدفع مرة واحدة بدون اشتراك؟ امتلك Pro بسعر المؤسسين.",
        priceNote: `دفعة واحدة فقط (بدل $${pricing.proPrice})`,
        renewalNote: `تحديثات مجانية حتى إطلاق Windows · ثم $${pricing.proRenewalPrice}/سنة اختياري`,
        features: [
          "كل مميزات الاشتراك الميكرو — ادفع مرة واحدة",
          "Reverse Cast مع تحكم كامل بالماوس والكيبورد",
          "Shared Keyboard & Mouse بين الأجهزة",
          "استخدام التابلت كـ Webcam ومايك للماك",
          "أكتر من تابلت شغالين في نفس الوقت",
          "نسخة Windows Host أول ما تنزل (Phase 2)",
        ],
        cta: `ثبّت رخصة المؤسسين — $${pricing.founderPrice}`,
      },
    ],
    includedBullets: [
      `ابدأ بـ ${pricing.betaFreeDays} يوم مجانًا بالكامل (بدون بطاقة بنكية) لأول ${pricing.betaUserCap.toLocaleString()} مستخدم`,
      "تمديد شاشة الماك لاسلكيًا بالـ Wi-Fi أو بسلك USB-C بدون أي تأخير",
      "نافذة التحكم بالأندرويد من الماك (Reverse Cast) + سحب وإفلات الملفات",
      `مفتاح تفعيل مربوط بـ ${pricing.devicesPerLicense.ar} (وتطبيق الأندرويد مجاني)`,
      "يشتغل بكفاءة على Huawei MatePad بدون خدمات قوقل وعلى كل تابلت أندرويد",
      "يعمل Offline بالكامل بعد التفعيل على الماك",
    ],
    refundHeadline: `ضمان استرجاع المبلغ لمدة ${pricing.refundWindowDays} يومًا`,
    refundBody:
      "لو ما اشتغل التطبيق بالسلاسة اللي تتوقعها على جهازك الماك والتابلت خلال 14 يومًا، ابعتلنا رسالة ونرجّع لك المبلغ كاملًا بدون أي تعقيد.",
    specsTitle: "المواصفات الموثّقة وتفاصيل الأمان",
    specs: {
      macosLabel: "تطبيق الماك الرئيسي",
      macosValue: `macOS ${versions.macos.minVersion}+ (${versions.macos.codename}) · معالجات Apple Silicon (arm64) و Intel (x86_64)`,
      androidLabel: "تطبيق الأندرويد (APK مجاني)",
      androidValue: `أندرويد ${versions.android.minVersion}+ (minSdk ${versions.android.minSdk}) · يعمل بدون خدمات Google Play`,
      versionLabel: "الإصدار الحالي",
      versionValue: `Duetoo v${versions.appVersion} (macOS DMG + Android APK)`,
      licenseLabel: "حماية الرخصة",
      signingLabel: "حالة التوقيع على macOS",
      signingNotarized: "موقّع وموثّق رسميًا من Apple (Notarized)",
      signingUnsignedBadge: "نسخة وصول مبكر (قيد توثيق Apple Notarization)",
      signingUnsignedToggle: "طريقة الفتح لأول مرة على الماك (Gatekeeper)",
      signingUnsignedExplanation:
        "توثيق Apple Developer قيد الإتمام للإصدار العام. في نسخة الوصول المبكر: اضغط كليك يمين على Duetoo.app ← اختر Open في أول مرة فقط، ثم فعّل صلاحيتي تسجيل الشاشة وتسهيلات الاستخدام.",
      tabletsTitle: "أجهزة التابلت المختبرة",
    },
  },
  checkout: {
    closeLabel: "إغلاق نافذة الطلب",
    offerSummary: `عرض المؤسسين Pro · $${pricing.founderPrice} دفعة واحدة (بدل $${pricing.proPrice})`,
    waitlist: {
      title: `احجز مقعدك في عرض المؤسسين — Pro ($${pricing.founderPrice})`,
      subtitle:
        `ثبّت باقة Pro بسعر $${pricing.founderPrice} (بدل $${pricing.proPrice}) ومعاها تحديثات مجانية حتى إطلاق Windows. بنبعتلك رابط الدفع السهل في بلدك فور فتح دفعتك — بدون تسجيل حساب.`,
      emailLabel: "البريد الإلكتروني",
      emailPlaceholder: "you@domain.com",
      tabletLabel: "نوع تابلت الأندرويد عندك",
      tabletOptions: [
        { value: "huawei_matepad", label: "Huawei MatePad (HarmonyOS / بدون خدمات قوقل)" },
        { value: "samsung_galaxy_tab", label: "Samsung Galaxy Tab" },
        { value: "xiaomi_redmi_pad", label: "Xiaomi / Redmi Pad" },
        { value: "lenovo_tab", label: "Lenovo Tab" },
        { value: "other_android", label: "تابلت أو موبايل أندرويد آخر" },
      ],
      submitButton: `ثبّت عرض المؤسسين — Pro $${pricing.founderPrice}`,
      submittingButton: "جاري الحجز…",
      successTitle: "تم تثبيت حجزك بسعر المؤسسين.",
      successBody:
        `سجّلنا بريدك ونوع التابلت للبيتا المفتوحة (60 يوم مجانًا) + تثبيت سعر المؤسسين ($${pricing.founderPrice}).`,
      errorGeneric: "تأكد من كتابة بريد إلكتروني صحيح وحاول مرة ثانية.",
    },
    manual: {
      title: `احصل على باقة Pro للمؤسسين ($${pricing.founderPrice})`,
      subtitle: "بدون إنشاء حساب. اختر أسهل طريقة دفع متاحة في بلدك:",
      methodsLabel: `1. اختر طريقة الدفع المناسبة لك ($${pricing.founderPrice} لمرة واحدة)`,
      cardCta: "الدفع بالبطاقة / Apple Pay (السعودية والخليج والعالم / بطاقة STC Pay)",
      cardSubnote: "يدعم بطاقات Visa و Mastercard و Apple Pay وبطاقة STC Pay الرقمية.",
      instapayTitle: "تحويل فوري عبر إنستاباي InstaPay (مصر)",
      instapayCopy: "انسخ عنوان InstaPay",
      instapayCopied: "تم النسخ ✓",
      instapayOpenApp: "افتح رابط InstaPay",
      paypalCta: `ادفع $${pricing.founderPrice} عبر PayPal`,
      directTransferNote:
        "تفضّل تحويل مباشر في بلدك (STC Pay / تحويل بنكي محلي)؟ اضغط زر واتساب بالأسفل ونبعتلك بيانات التحويل فورًا.",
      step2Title: "2. ابعت صورة الإيصال على واتساب",
      step2Body:
        "اضغط الزر بالأسفل لفتح محادثة واتساب برسالة جاهزة وأرفق سكرين شوت التحويل.",
      step2WhatsappCta: "إرسال الإيصال عبر واتساب",
      step2EmailFallback: "إرسال الإيصال عبر البريد",
      step3Title: "3. استلم مفتاح التفعيل الخاص بجهازك خلال أقل من ساعة",
      step3Body:
        "يصلك مفتاح ترخيص شخصي مخصّص لك (يُفعّل حتى جهازين ماك + عدد مفتوح من التابلت) مع روابط تحميل DMG و APK.",
      whatsappPrefill:
        `أهلًا duetoo! حابب أفعل عرض المؤسسين Pro ($${pricing.founderPrice}) — مرفق إيصال التحويل / أو ابعتولي بيانات التحويل المباشر في بلدي.`,
      noAccountNote: "لا نطلب ولا نخزّن أي بيانات بطاقات على موقعنا · ضمان استرجاع 14 يومًا.",
    },
    mor: {
      title: `دفع فوري آمن — Pro للمؤسسين ($${pricing.founderPrice})`,
      subtitle:
        "ادفع بالبطاقة أو Apple Pay (بما فيها بطاقة STC Pay). يصلك مفتاح التفعيل الشخصي للماك وروابط التحميل تلقائيًا فور إتمام الدفع.",
      cta: `متابعة للدفع الآمن — $${pricing.founderPrice}`,
      instantDeliveryNote: "إصدار تلقائي فوري لمفتاح التفعيل · بدون إنشاء حساب.",
      refundReminder: `مشمول بضمان الاسترجاع الكامل لمدة ${pricing.refundWindowDays} يومًا.`,
    },
  },
  betaAndVote: {
    beta: {
      eyebrow: "البيتا المفتوحة (60 يومًا مجانًا)",
      title: "معاك ماك بوك + تابلت أندرويد؟ استخدمه مجانًا لمدة 60 يوم.",
      description:
        `انضم للبيتا المفتوحة لمدة 60 يومًا مجانًا بدون بطاقة بنكية (أول 1,000 مستخدم) عبر Google Play أو ملف APK المباشر لهواوي MatePad مع تطبيق الماك — شامل كل التحديثات وتثبيت سعر المؤسسين ($${pricing.founderPrice}).`,
      perks: [
        "60 يوم مجانًا بالكامل · بدون بطاقة بنكية · كل ميزات Pro والتحديثات",
        "ملف APK مباشر لأجهزة Huawei MatePad + متجر Google Play + macOS 14+",
        `تثبيت سعر $${pricing.annualMonthlyPrice}/شهر أو رخصة المؤسسين ($${pricing.founderPrice}) بعد البيتا`,
      ],
      cta: "انضم لبيتا الـ 60 يوم المجانية",
    },
    vote: {
      eyebrow: "تصويت المنصة القادمة",
      title: "إيه المنصة اللي تحب نضيفها بعد كده؟",
      subtitle:
        "ربط الماك بالأندرويد جاهز. صوّت بضغطة واحدة للخطوة الجاية.",
      options: {
        windows_host: {
          title: "Windows Host (ويندوز مع أندرويد)",
          subtitle: "تحويل تابلت الأندرويد لشاشة ثانية لأجهزة Windows 11",
        },
        ipados_guest: {
          title: "iPadOS Guest (الآيباد بدون قيد الحساب)",
          subtitle: "ربط الماك أو الويندوز بالآيباد بدون شرط نفس حساب Apple ID",
        },
      },
      emailPlaceholder: "بريدك لتنبيهك عند الإطلاق (اختياري)",
      submitButton: "تأكيد التصويت",
      submittingButton: "جاري الحفظ…",
      successMessage: "تم تسجيل صوتك — شكرًا ليك!",
    },
  },
  faq: {
    eyebrow: "أسئلة سريعة",
    title: "كل حاجة محتاج تعرفها ببساطة.",
    subtitle: "التوافق مع هواوي، حماية الرخصة، وطرق الدفع السهلة في مصر والخليج.",
    items: [
      {
        question: "إيه الفرق بين duetoo وبين Apple Sidecar أو البرامج التانية؟",
        answer:
          `Apple Sidecar مقفول على الآيباد وبنفس حساب Apple ID فقط، والبرامج التانية غالبًا باشتراك سنوي متكرر أو حسابات سحابية. duetoo شراء مرة واحدة وتمتلك نسختك للأبد — تبدأ من $${pricing.standardPrice} لباقة Standard (وعرض مؤسسين Pro $${pricing.founderPrice} لأول 100 مشترك).`,
      },
      {
        question: "هل يشتغل على تابلت Huawei MatePad بدون خدمات قوقل؟",
        answer:
          "أيوة 100% — أجهزة Huawei MatePad (بنظام HarmonyOS أو بدون خدمات قوقل) مختبرة بشكل أساسي، والتطبيق مش بيعتمد على خدمات قوقل نهائيًا ومتوفر كملف APK مباشر بجانب متجر Play.",
      },
      {
        question: "أوصّل بالـ Wi-Fi ولا بسلك USB-C؟",
        answer:
          "الاتنين موجودين معاك. الـ Wi-Fi (5GHz) يديك حرية بدون أسلاك، وسلك الـ USB-C يديك سرعة 60fps فورية بدون أي تأخير حتى لو شبكة الواي فاي زحمة.",
      },
      {
        question: "إزاي بيشتغل مفتاح التفعيل؟ وهل بيحتاج إنترنت كل مرة؟",
        answer:
          "تطبيق الأندرويد مجاني تمامًا تنزله على كل أجهزتك. مفتاح التفعيل الشخصي بتدخله مرة واحدة بس على تطبيق الماك (لحد جهازين ماك شخصيين وتقدر تنقله لو غيرت جهازك)، وبعد التفعيل بيشتغل Offline بالكامل بدون إنترنت.",
      },
      {
        question: "إيه طرق الدفع المتاحة لو أنا في مصر أو السعودية أو الخليج؟",
        answer:
          "متاح الدفع بالبطاقات و Apple Pay (بما فيها بطاقة STC Pay في السعودية والخليج) و PayPal، ومتاح في مصر التحويل الفوري المباشر عبر إنستاباي (InstaPay) بدون أي تعقيد.",
      },
      {
        question: "طيب لو جربته وما اشتغلش كويس على التابلت بتاعي؟",
        answer:
          "معاك ضمان استرجاع واضح لمدة 14 يومًا. لو واجهتك أي مشكلة توافق على جهازك ما قدرناش نحلها، ابعتلنا رسالة بإيصال الدفع وبنرجعلك المبلغ كاملًا.",
      },
    ],
  },
  betaPage: {
    backHome: "الرجوع للصفحة الرئيسية",
    eyebrow: "البيتا المفتوحة (60 يومًا مجانًا) ودليل التشغيل",
    title: "شغّل duetoo في 3 دقائق.",
    subtitle:
      "نزّل تطبيق الماك (v1.0.0) وتطبيق الأندرويد المجاني على Huawei MatePad أو Samsung Galaxy Tab أو Xiaomi أو Lenovo.",
    channelsTitle: "1. نزّل التطبيق لأجهزتك",
    channels: {
      macDmg: {
        title: "تطبيق الماك الرئيسي (DMG)",
        badge: `macOS ${versions.macos.minVersion}+ · Apple Silicon و Intel`,
        description:
          "تطبيق خفيف في شريط الماك لتمديد الشاشة، والتحكم بالأندرويد، ونقل الملفات.",
        ctaReady: "تحميل نسخة الماك DMG",
        ctaPending: "اطلب رابط DMG من النموذج بالأسفل",
      },
      huaweiApk: {
        title: "ملف Android APK مباشر (لهواوي وغيره)",
        badge: `أندرويد ${versions.android.minVersion}+ · بدون خدمات قوقل`,
        description:
          "ملف APK مجاني ومستقل يشتغل مباشرة على Huawei MatePad وأي تابلت أندرويد 8.0+.",
        ctaReady: "تحميل ملف APK المباشر",
        ctaPending: "اطلب ملف APK بالأسفل",
      },
      googlePlay: {
        title: "اختبار Google Play المغلق",
        badge: "تحديثات تلقائية لمدة 60 يومًا مجانًا",
        description:
          "اشترك بإيميل متجر Google Play لاستلام التحديثات التلقائية على سامسونج وشاومي ولينوفو.",
        ctaReady: "انضم لاختبار Google Play",
        ctaPending: "سجّل إيميلك لدعوة Play بالأسفل",
      },
    },
    stepsTitle: "2. وصّل جهازينك في 3 خطوات بسيطة",
    steps: [
      {
        title: "افتح Duetoo على الماك",
        body: "انقل Duetoo.app لمجلد Applications. في نسخ البيتا اضغط كليك يمين ← Open أول مرة، وفعّل صلاحيتي Screen Recording و Accessibility.",
      },
      {
        title: "افتح Duetoo على التابلت",
        body: "ثبّت التطبيق من Play أو ملف الـ APK، وخلي الجهازين على نفس شبكة الـ Wi-Fi أو وصّلهم بسلك USB-C.",
      },
      {
        title: "امسح كود QR وابدأ شغلك",
        body: "امسح كود الـ QR من شريط الماك مرة واحدة — واسحب أول نافذة من الماك لشاشة التابلت مباشرة.",
      },
    ],
    joinCardTitle: `انضم للبيتا وثبّت سعر المؤسسين — Pro ($${pricing.founderPrice})`,
    joinCardSubtitle:
      `اكتب بريدك ونوع التابلت — هنبعتلك روابط التحميل المباشرة ونحجزلك باقة Pro بسعر $${pricing.founderPrice}.`,
  },
  guidesPage: {
    backHome: "العودة للرئيسية",
    eyebrow: "شروحات ومقارنات",
    title: "أدلة بسيطة لمستخدمي الماك مع تابلت أندرويد.",
    subtitle:
      "خطوات عملية للحصول على شاشة ثانية بسرعة 60fps بدون تعقيد.",
    upcomingBadge: "مقالات قريبًا",
    plannedTopics: [
      {
        slug: "huawei-matepad-second-screen-for-macbook",
        title: "إزاي تحوّل Huawei MatePad لشاشة ثانية للماك بوك بدون خدمات قوقل",
        summary:
          "خطوات التوصيل بالواي فاي أو سلك USB-C على نظام HarmonyOS في أقل من 3 دقائق.",
      },
      {
        slug: "samsung-galaxy-tab-macos-extended-display",
        title: "تشغيل Samsung Galaxy Tab كشاشة ماك ممتدة بدقة HiDPI وسرعة 60fps",
        summary:
          "أفضل إعدادات الصورة وتشغيل Reverse Cast بين الماك وجالاكسي تاب.",
      },
      {
        slug: "apple-sidecar-alternatives-for-android-tablets",
        title: "مقارنة صريحة: Apple Sidecar ولا Duet Display ولا duetoo؟",
        summary:
          "إمتى يكون Sidecar المجاني كافي، وإمتى تحتاج duetoo لمكتبك.",
      },
    ],
  },
  footer: {
    tagline: "مكتب واحد وشاشتين — شاشة ماك ممتدة، تحكم بالأندرويد، ونقل ملفات فوري.",
    guidesLabel: "مقالات قريبًا",
    betaLabel: "بيتا 60 يومًا مجانًا",
    supportEmailLabel: "راسلنا بالبريد",
    whatsappLabel: "واتساب",
    copyright: `© ${new Date().getFullYear()} duetoo. جميع الحقوق محفوظة.`,
    localPrivacyNote: "اتصال محلي مشفّر 100% · بدون حسابات سحابية.",
  },
};
