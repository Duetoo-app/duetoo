import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "./types";

const { versions, pricing, demoDeviceName } = siteConfig;

export const arDictionary: SiteDictionary = {
  locale: "ar",
  seo: {
    title: "Duetoo — حوّل تابلت الأندرويد عندك لشاشة تانية حقيقية للماك",
    description:
      "مدّد شاشة الماك أو اعرضها كمرآة على تابلت أندرويد زي Huawei MatePad 11 (TXZ-W09) عبر Wi-Fi المحلي أو USB-C. تحكم بالتابلت ونقل ملفات بدون حسابات سحابية.",
  },
  nav: {
    features: "المميزات",
    screens: "صور التطبيق",
    compare: "المقارنة",
    pricing: "الأسعار",
    beta: "البيتا",
    cta: "انضم للبيتا",
    switchLangLabel: "EN",
    switchLangHref: "/en",
  },
  hero: {
    headline: "حوّل تابلت الأندرويد عندك لشاشة تانية حقيقية للماك",
    subheadline:
      "مدّد شاشة الماك أو اعرضها كمرآة على تابلت الأندرويد عبر Wi-Fi المحلي أو USB-C، واسحب ملفاتك بين الجهازين وتحكّم في التابلت من الماك — من غير حسابات أو اشتراكات إجبارية.",
    primaryCta: `احجز Pro للمؤسسين — $${pricing.founderPrice}`,
    secondaryCta: "انضم للبيتا",
    trustLine: `macOS ${versions.macos.minVersion}+ · أندرويد ${versions.android.minVersion}+ · مجرّب على ${demoDeviceName} بدون خدمات جوجل`,
    videoToggleFilm: "فيديو سريع (٣٧ ثانية)",
    videoToggleTour: "صور التطبيق",
    soundOn: "كتم الصوت",
    soundOff: "شغّل الصوت",
    videoTodoNote: "تعليق صوتي عربي · اللقطات تشمل مشاهد مكتب تجريبية",
    quickSteps: [
      {
        step: "01",
        title: "افتح Duetoo على الجهازين",
        detail: "تطبيق خفيف في شريط الماك وتطبيق استقبال للتابلت.",
      },
      {
        step: "02",
        title: "اربط بـ Wi-Fi أو USB-C",
        detail: "امسح كود QR على الشبكة المحلية، أو وصّل كابل USB-C لأقل زمن استجابة.",
      },
      {
        step: "03",
        title: "اشتغل على الشاشتين سوا",
        detail: "مدّد سطح مكتب الماك، تحكّم في التابلت، وانقل ملفاتك محليًا.",
      },
    ],
  },
  gallery: {
    eyebrow: "من داخل Duetoo",
    title: "لقطات من واجهة التحكم على الماك",
    subtitle: `صور مباشرة من Duetoo v${versions.appVersion} أثناء التوصيل مع ${demoDeviceName}.`,
    recordingTodoLabel: "TODO: إضافة تسجيل شاشة قصير حقيقي لسحب نافذة من الماك إلى التابلت.",
    items: [
      {
        id: "devices",
        label: "Devices",
        caption: `بطاقة ${demoDeviceName} المتصل مع نوع الاتصال والأزرار السريعة وقائمة الأجهزة المقترنة.`,
        alt: `تبويب Devices في Duetoo على الماك ويعرض ${demoDeviceName} متصلًا عبر Wi-Fi`,
      },
      {
        id: "displays",
        label: "Displays",
        caption: "مساحة ترتيب الشاشات مع التبديل بين Extend و Mirror وإعدادات الترميز.",
        alt: "تبويب Displays في Duetoo على الماك ويعرض ترتيب الشاشة الداخلية والشاشة الخارجية",
      },
      {
        id: "filedrop",
        label: "File Drop",
        caption: `قائمة نقل الملفات المباشرة أثناء إرسال صورة إلى ${demoDeviceName} على الشبكة المحلية.`,
        alt: `تبويب File Drop في Duetoo على الماك أثناء نقل صورة إلى ${demoDeviceName}`,
      },
    ],
  },
  features: {
    eyebrow: "المميزات الأساسية",
    title: "معمول عشان يجمع الماك مع تابلت الأندرويد",
    subtitle: "أربع وظائف رئيسية بتشتغل محليًا على شبكتك أو عبر كابل USB-C.",
    items: [
      {
        id: "extend",
        tag: "Wi-Fi و USB-C",
        title: "تمديد شاشة الماك وعرضها كمرآة (Mirror)",
        description:
          "استخدم Huawei MatePad أو Samsung Galaxy Tab أو Xiaomi Pad أو Lenovo Tab كشاشة إضافية للماك، ووصّل كابل USB-C لزمن استجابة منخفض.",
        alt: `مشهد مركّب يعرض سطح مكتب الماك ممدّدًا على شاشة ${demoDeviceName}`,
      },
      {
        id: "reverse",
        tag: "Pro",
        title: "Reverse Cast (شاشة الأندرويد على الماك)",
        description:
          "افتح شاشة التابلت في نافذة عائمة على الماك واتحكم فيها بالكيبورد والتراكباد بتاع الماك.",
        alt: `مشهد مركّب يعرض شاشة ${demoDeviceName} عائمة فوق نافذة Duetoo Control Center على الماك`,
      },
      {
        id: "filedrop",
        tag: "نقل محلي",
        title: "نقل الملفات (Mac ⇄ Android)",
        description:
          "ابعت الصور وملفات PDF والمستندات بين الماك والأندرويد عبر اتصال محلي مشفّر. الملفات بتتحفظ في Downloads/Duetoo.",
        alt: `تبويب File Drop في Duetoo على الماك أثناء نقل ملف إلى ${demoDeviceName}`,
      },
      {
        id: "license",
        tag: "بدون سحابة",
        title: "بيشتغل Offline بعد التفعيل",
        description:
          "اقتران محلي بكود QR أو رمز من 6 أرقام. التفعيل بيحصل مرة واحدة على الماك وبيغطي جهازي ماك شخصيين.",
        alt: `تبويب Devices في Duetoo على الماك ويعرض ${demoDeviceName} متصلًا عبر Wi-Fi`,
      },
    ],
    betaStripTitle: "قيد الاختبار حاليًا (Beta)",
    betaStripItems: [
      {
        name: "الكيبورد والماوس المشتركين",
        badge: "Beta",
        description: "حرّك مؤشر الماك من طرف الشاشة للتابلت. الميزة لسه بتتثبّت في البيتا.",
      },
      {
        name: "الحافظة المشتركة (Shared Clipboard)",
        badge: "Beta",
        description: "انسخ النص بين الماك والأندرويد. معمولة بوسم Beta لحد ما تتثبّت كل الحالات.",
      },
    ],
  },
  comparison: {
    eyebrow: "المقارنة",
    title: "فين مكان Duetoo بين البدائل؟",
    subtitle: "مقارنة واضحة لو مكتبك بيجمع ماك بوك مع تابلت أندرويد.",
    swipeHint: "اسحب يمين أو شمال عشان تشوف كل الأعمدة",
    columns: {
      feature: "الميزة",
      sidecar: "Apple Sidecar",
      phoneLink: "Microsoft Phone Link",
      ecosystems: "أنظمة الشركات (هواوي / سامسونج / شاومي)",
      duetoo: "Duetoo",
    },
    rows: [
      {
        feature: "بيشتغل على macOS",
        sidecar: { status: "yes", text: "مدمج في الماك" },
        phoneLink: { status: "no", text: "ويندوز فقط" },
        ecosystems: { status: "no", text: "لابتوبات ويندوز فقط" },
        duetoo: { status: "yes", text: `macOS ${versions.macos.minVersion}+` },
      },
      {
        feature: "بيشتغل مع تابلت أندرويد",
        sidecar: { status: "no", text: "آيباد فقط" },
        phoneLink: { status: "partial", text: "أجهزة محدودة" },
        ecosystems: { status: "no", text: "محصور بلابتوب نفس الماركة" },
        duetoo: { status: "yes", text: "أندرويد 8.0+ و HarmonyOS" },
      },
      {
        feature: "تمديد الشاشة (Extend)",
        sidecar: { status: "yes", text: "آيباد فقط" },
        phoneLink: { status: "no", text: "عرض تطبيقات فقط" },
        ecosystems: { status: "partial", text: "محصور بلابتوب الشركة" },
        duetoo: { status: "yes", text: "Wi-Fi و USB-C بزمن استجابة منخفض" },
      },
      {
        feature: "Reverse Cast (أندرويد ← ماك)",
        sidecar: { status: "no", text: "غير مدعوم" },
        phoneLink: { status: "partial", text: "ويندوز فقط" },
        ecosystems: { status: "partial", text: "لابتوب الشركة فقط" },
        duetoo: { status: "yes", text: "نافذة عائمة على الماك (Pro)" },
      },
      {
        feature: "نقل الملفات (File Drop)",
        sidecar: { status: "partial", text: "AirDrop (أجهزة آبل فقط)" },
        phoneLink: { status: "partial", text: "ويندوز فقط" },
        ecosystems: { status: "partial", text: "نفس الماركة فقط" },
        duetoo: { status: "yes", text: "نقل محلي Mac ⇄ Android" },
      },
      {
        feature: "من غير إجبار على حساب واحد",
        sidecar: { status: "no", text: "لازم نفس Apple ID" },
        phoneLink: { status: "no", text: "لازم حساب مايكروسوفت" },
        ecosystems: { status: "no", text: "لازم حساب الشركة" },
        duetoo: { status: "yes", text: "اقتران محلي · بدون حساب" },
      },
      {
        feature: "نظام التسعير",
        sidecar: { status: "partial", text: "مجاني (يشترط آيباد)" },
        phoneLink: { status: "partial", text: "مجاني (يشترط ويندوز)" },
        ecosystems: { status: "no", text: "يشترط لابتوب من نفس الماركة" },
        duetoo: { status: "yes", text: `شراء مرة واحدة يبدأ من $${pricing.standardPrice}` },
      },
    ],
    candidNote:
      "عندك ماك حديث وآيباد على نفس حساب Apple؟ ميزة Apple Sidecar المجانية مناسبة ليك. Duetoo معمول لأجهزة الماك مع تابلت الأندرويد.",
  },
  pricing: {
    eyebrow: "الأسعار",
    title: "اشتري مرة واحدة. واحتفظ بنسختك. وتحديثات سنة مشمولة.",
    subtitle:
      "مفيش اشتراكات إجبارية. تجديد التحديثات بعد أول سنة اختياري — والنسخة اللي اشتريتها بتفضل شغالة معاك.",
    scarcityZeroSold: `عرض المؤسسين لأول ${pricing.founderCap} رخصة فقط`,
    scarcityWithSold: `اتحجز ${pricing.soldCount} من أصل ${pricing.founderCap} رخصة مؤسسين · متبقي ${pricing.remainingCount}`,
    paymentMethodsHint: "البطاقات · Apple Pay · بطاقة STC Pay · InstaPay · PayPal",
    modelNote:
      "لما فترة التحديثات تخلص، النسخة المثبّتة عندك بتكمل شغل Offline عادي، وتجديد التحديثات اختياري تمامًا.",
    tiers: [
      {
        id: "standard",
        name: "Standard",
        tagline: "للاستخدام اليومي كشاشة تانية عبر Wi-Fi و USB-C.",
        priceUsd: pricing.standardPrice,
        priceNote: "مرة واحدة · احتفظ بالنسخة دي",
        renewalNote: `تحديثات سنة مشمولة · تجديد اختياري $${pricing.standardRenewalPrice}/سنة`,
        features: [
          "تمديد شاشة الماك وعرضها كمرآة (Mirror) عبر Wi-Fi و USB-C",
          "نقل الملفات (Mac ⇄ Android)",
          "الحافظة المشتركة (Beta)",
          "جهازي ماك + أجهزة تابلت أندرويد متعددة للاستخدام الشخصي",
          "دعم Huawei MatePad بدون خدمات جوجل",
        ],
        cta: `احجز Standard — $${pricing.standardPrice}`,
      },
      {
        id: "pro",
        name: "Pro",
        badge: `عرض المؤسسين · أول ${pricing.founderCap}`,
        tagline: "تحكم كامل بالاتجاهين ودعم أكتر من تابلت ونسخة Windows عند إطلاقها.",
        priceUsd: pricing.founderPrice,
        regularPriceUsd: pricing.proPrice,
        priceNote: `سعر المؤسسين مرة واحدة (بدل $${pricing.proPrice})`,
        renewalNote: `تحديثات مجانية لحد إطلاق Windows Host · وبعدها $${pricing.proRenewalPrice}/سنة اختياري`,
        features: [
          "كل مميزات باقة Standard",
          "Reverse Cast مع تحكم بالماوس والكيبورد",
          "الكيبورد والماوس المشتركين (Beta)",
          "استخدام التابلت كـ Webcam ومايك للماك",
          "أكتر من تابلت شغالين في نفس الوقت",
          "نسخة Windows Host أول ما تنزل (Phase 2)",
        ],
        cta: `احجز Pro للمؤسسين — $${pricing.founderPrice}`,
      },
    ],
    refundHeadline: `ضمان استرجاع خلال ${pricing.refundWindowDays} يوم`,
    refundBody:
      "لو Duetoo ما اشتغلش كويس على الماك وتابلت الأندرويد عندك خلال 14 يوم من الشراء، تواصل معانا بإيصال الدفع عشان تسترجع المبلغ.",
    specsTitle: "مواصفات التشغيل والحالة",
    specs: {
      macosLabel: "جهاز الماك (Host)",
      macosValue: `macOS ${versions.macos.minVersion}+ (${versions.macos.codename}) · معالجات Apple Silicon (arm64) و Intel (x86_64)`,
      androidLabel: "تطبيق التابلت",
      androidValue: `أندرويد ${versions.android.minVersion}+ (minSdk ${versions.android.minSdk}) · لا يحتاج خدمات جوجل`,
      versionLabel: "الإصدار",
      versionValue: `Duetoo v${versions.appVersion} (بيتا مغلقة — مفيش تحميل عام حاليًا)`,
      licenseLabel: "نطاق الرخصة",
      signingLabel: "حالة التوقيع على macOS",
      signingNotarized: "موقّع وموثّق من Apple",
      signingUnsignedBadge: "نسخة وصول مبكر (قبل توثيق Apple Notarization)",
      signingUnsignedToggle: "إزاي تفتح التطبيق أول مرة مع macOS Gatekeeper",
      signingUnsignedExplanation:
        "توثيق Apple Developer لسه جاري للإصدار العام. في البيتا المغلقة، اضغط كليك يمين على Duetoo.app واختار Open مرة واحدة، وبعدين اسمح بصلاحيات Screen Recording و Accessibility من إعدادات النظام.",
      tabletsTitle: "أجهزة التابلت المستهدفة",
    },
  },
  checkout: {
    closeLabel: "إغلاق نافذة الحجز",
    plans: {
      standard: {
        planId: "standard",
        planName: "Standard",
        priceUsd: pricing.standardPrice,
        offerSummary: `Standard · $${pricing.standardPrice} مرة واحدة`,
        title: `احجز باقة Standard — $${pricing.standardPrice}`,
        subtitle:
          "ادفع مرة واحدة واحتفظ بالنسخة دي مع سنة تحديثات مشمولة. سيب إيميلك ونوع التابلت وهنبلّغك أول ما الدفع يفتح.",
        submitLabel: `احجز Standard — $${pricing.standardPrice}`,
        whatsappPrefill: `أهلًا Duetoo، عايز أحجز باقة Standard ($${pricing.standardPrice} مرة واحدة).`,
      },
      pro: {
        planId: "pro",
        planName: "Pro Founder",
        priceUsd: pricing.founderPrice,
        regularPriceUsd: pricing.proPrice,
        offerSummary: `Pro Founder · $${pricing.founderPrice} مرة واحدة (بدل $${pricing.proPrice})`,
        title: `احجز باقة Pro للمؤسسين — $${pricing.founderPrice}`,
        subtitle: `ثبّت باقة Pro بسعر $${pricing.founderPrice} (بدل $${pricing.proPrice}) ومعاها تحديثات لحد إطلاق Windows Host. سيب إيميلك ونوع التابلت من غير إنشاء حساب.`,
        submitLabel: `احجز Pro للمؤسسين — $${pricing.founderPrice}`,
        whatsappPrefill: `أهلًا Duetoo، عايز أحجز باقة Pro للمؤسسين ($${pricing.founderPrice} مرة واحدة).`,
      },
    },
    waitlist: {
      emailLabel: "البريد الإلكتروني",
      emailPlaceholder: "you@domain.com",
      tabletLabel: "نوع تابلت الأندرويد",
      tabletOptions: [
        { value: "huawei_matepad", label: "Huawei MatePad (HarmonyOS / بدون خدمات جوجل)" },
        { value: "samsung_galaxy_tab", label: "Samsung Galaxy Tab" },
        { value: "xiaomi_redmi_pad", label: "Xiaomi / Redmi Pad" },
        { value: "lenovo_tab", label: "Lenovo Tab" },
        { value: "other_android", label: "تابلت أو موبايل أندرويد تاني" },
      ],
      submittingButton: "جاري الحجز…",
      successTitle: "تم تسجيل حجزك.",
      successBody:
        "سجّلنا إيميلك والباقة اللي اخترتها ونوع التابلت. لو عايز تجرّب بدري، انضم لقائمة البيتا المغلقة.",
      errorGeneric: "اكتب بريد إلكتروني صحيح وجرّب تاني.",
    },
    manual: {
      subtitle: "من غير حساب. اختار طريقة الدفع المناسبة ليك:",
      methodsLabel: "1. اختار طريقة الدفع",
      cardCta: "ادفع بالبطاقة / Apple Pay (شامل بطاقة STC Pay)",
      cardSubnote: "Visa و Mastercard و Apple Pay وبطاقة STC Pay.",
      instapayTitle: "InstaPay (مصر)",
      instapayCopy: "نسخ عنوان InstaPay",
      instapayCopied: "تم النسخ",
      instapayOpenApp: "افتح رابط InstaPay",
      paypalCta: "ادفع عبر PayPal",
      directTransferNote:
        "عايز طريقة تحويل محلي تانية؟ ابعتلنا على واتساب وهنرد عليك ببيانات التحويل.",
      step2Title: "2. ابعت صورة التحويل على واتساب",
      step2Body: "أرفق إيصال الدفع في رسالة واتساب الجاهزة.",
      step2WhatsappCta: "ابعت الإيصال على واتساب",
      step2EmailFallback: "ابعت الإيصال بالإيميل",
      step3Title: "3. استلم مفتاح التفعيل الشخصي",
      step3Body: "هنبعتلك مفتاح التفعيل (لجهازي ماك) وتعليمات تثبيت نسخة البيتا المغلقة.",
      noAccountNote: "مفيش بيانات بطاقات بتتخزن على الموقع · ضمان استرجاع 14 يوم.",
    },
    mor: {
      subtitle:
        "ادفع بالبطاقة أو Apple Pay. مفتاح التفعيل وتعليمات التثبيت بتوصلك تلقائي بعد الدفع.",
      ctaPrefix: "كمّل للدفع",
      instantDeliveryNote: "تسليم تلقائي على الإيميل · من غير حساب Duetoo.",
      refundReminder: `مشمول بضمان استرجاع خلال ${pricing.refundWindowDays} يوم.`,
    },
  },
  makerAndProof: {
    makerEyebrow: "عن المطوّر",
    makerTitle: "مطوّر مستقل بيبني الأداة اللي كان محتاجها",
    makerBody:
      "TODO: اكتب نبذة حقيقية قصيرة عنك وعن سبب بناء Duetoo (مثلًا استخدام ماك بوك مع Huawei MatePad 11 والحاجة لشاشة تانية محلية).",
    makerNamePlaceholder: "TODO: اسم المطوّر",
    makerRolePlaceholder: "TODO: الدور / المدينة · صورة حقيقية هنا",
    proofEyebrow: "آراء مختبري البيتا",
    proofTitle: "تجارب حقيقية من مستخدمي البيتا",
    proofPlaceholder:
      "TODO: املا الجزء ده فقط باقتباسات حقيقية وموثّقة من مستخدمي البيتا بعد فترة الاختبار. ما تضيفش أي تقييمات أو أرقام مصطنعة.",
  },
  betaAndVote: {
    beta: {
      eyebrow: "البيتا المغلقة",
      title: "معاك ماك بوك وتابلت أندرويد؟ انضم للبيتا.",
      description:
        "مفيش تحميل عام حاليًا. اطلب دعوة للبيتا المغلقة لمدة 14 يوم للماك والأندرويد (اختبار Google Play المغلق أو APK مباشر لأجهزة Huawei MatePad).",
      perks: [
        "مفيش روابط تحميل عامة — الدعوات بتتبعت في دفعات صغيرة",
        "مجرّب على macOS 14+ (Apple Silicon و Intel) وأندرويد 8.0+",
        `المشاركين يقدروا يثبّتوا سعر باقة Pro للمؤسسين ($${pricing.founderPrice})`,
      ],
      cta: "انضم للبيتا",
    },
    vote: {
      eyebrow: "تصويت المنصة الجاية",
      title: "إيه المنصة اللي نبدأ بيها بعد كده؟",
      subtitle: "التركيز الحالي على macOS مع أندرويد. صوّت للأولوية الجاية.",
      options: {
        windows_host: {
          title: "Windows Host",
          subtitle: "Windows 11 مع تابلت أندرويد",
        },
        ipados_guest: {
          title: "iPadOS Guest",
          subtitle: "ماك أو ويندوز مع آيباد من غير نفس Apple ID",
        },
      },
      emailPlaceholder: "إيميلك لو عايز تنبيه عند الإطلاق (اختياري)",
      submitButton: "سجّل التصويت",
      submittingButton: "جاري الحفظ…",
      successMessage: "تم تسجيل صوتك — شكرًا ليك.",
    },
  },
  faq: {
    eyebrow: "أسئلة شائعة",
    title: "إجابات واضحة",
    subtitle: "التوافق، أجهزة هواوي، الرخص، ومواعيد البيتا.",
    items: [
      {
        question: "أقدر أحمّل Duetoo دلوقتي فورًا؟",
        answer:
          "لأ، مفيش تحميل عام حاليًا. Duetoo في مرحلة بيتا مغلقة لمدة 14 يوم — سجّل إيميلك ونوع التابلت في صفحة البيتا وهنبعتلك الدعوة في الدفعة الجاية.",
      },
      {
        question: "بيشتغل على Huawei MatePad بدون خدمات جوجل؟",
        answer: `أيوة. جهاز ${demoDeviceName} جهاز اختبار أساسي عندنَا. التطبيق مش معتمد على خدمات جوجل وبيتوزع كملف APK مباشر لأجهزة HarmonyOS.`,
      },
      {
        question: "أوصل بالـ Wi-Fi ولا كابل USB-C؟",
        answer:
          "الاتنين مدعومين. الـ Wi-Fi المحلي مريح من غير أسلاك، وتوصيل كابل USB-C بيديك أقل زمن استجابة لما الشبكة تكون زحمة.",
      },
      {
        question: "إزاي بتشتغل باقات Standard و Pro؟",
        answer: `بتشتري مرة واحدة وتحتفظ بالنسخة اللي اشتريتها. تحديثات أول سنة مشمولة، وتجديد التحديثات بعد كده اختياري ($${pricing.standardRenewalPrice}/سنة لـ Standard و $${pricing.proRenewalPrice}/سنة لـ Pro). عرض Pro للمؤسسين ($${pricing.founderPrice}) بيشمل التحديثات لحد إطلاق Windows Host.`,
      },
      {
        question: "هل الكيبورد والماوس المشتركين والحافظة المشتركة مستقرين بالكامل؟",
        answer:
          "الميزتين حاليًا بوسم Beta لحد ما تتثبّت كل الحالات على مختلف أجهزة الأندرويد. التركيز الأساسي دلوقتي على تمديد/عكس الشاشة و Reverse Cast و File Drop.",
      },
      {
        question: "إيه اللي يحصل لو ما اشتغلش كويس على التابلت بتاعي؟",
        answer: `المشتريات مشمولة بضمان استرجاع خلال ${pricing.refundWindowDays} يوم لو ظهرت مشكلة توافق ما اتقدرتش تتحل.`,
      },
    ],
  },
  betaPage: {
    seoTitle: "انضم للبيتا المغلقة ودليل الإعداد · Duetoo",
    seoDescription:
      "اطلب دعوة للبيتا المغلقة لتطبيق Duetoo لمدة 14 يوم على macOS وتابلت الأندرويد (Huawei MatePad و Galaxy Tab و Xiaomi Pad و Lenovo Tab).",
    backHome: "الرجوع لصفحة Duetoo الرئيسية",
    eyebrow: "البيتا المغلقة",
    title: "انضم لبيتا Duetoo لمدة 14 يوم",
    subtitle: `مفيش تحميل عام حاليًا. اطلب دعوة لنسخة macOS ${versions.macos.minVersion}+ وأندرويد ${versions.android.minVersion}+ (${demoDeviceName} وأجهزة أندرويد تانية).`,
    availabilityNotice:
      "تنويه البيتا المغلقة: النسخ بتتبعت للمشاركين المدعوين عبر الإيميل فقط. مفيش روابط تحميل عامة شغالة حاليًا.",
    channelsTitle: "مسارات التوزيع (بالدعوة فقط)",
    channels: {
      macDmg: {
        title: "تطبيق الماك (Host)",
        badge: `macOS ${versions.macos.minVersion}+ · Apple Silicon و Intel`,
        description:
          "تطبيق شريط القوائم على الماك لتمديد/عكس الشاشة و Reverse Cast و File Drop.",
        ctaReady: "انضم للبيتا",
        ctaPending: "انضم للبيتا",
      },
      huaweiApk: {
        title: "ملف Android APK مباشر (مناسب لهواوي)",
        badge: `أندرويد ${versions.android.minVersion}+ · بدون خدمات جوجل`,
        description: `ملف APK مستقل مجرّب على ${demoDeviceName} (HarmonyOS / بدون خدمات جوجل) وتابلت أندرويد 8.0+.`,
        ctaReady: "انضم للبيتا",
        ctaPending: "انضم للبيتا",
      },
      googlePlay: {
        title: "اختبار Google Play المغلق",
        badge: "مسار Play Store لمدة 14 يوم",
        description: "مسار بالدعوة بإيميل Google Play لتحديثات البيتا التلقائية.",
        ctaReady: "انضم للبيتا",
        ctaPending: "انضم للبيتا",
      },
    },
    stepsTitle: "خطوات التشغيل بعد ما توصلك الدعوة",
    steps: [
      {
        title: "التثبيت على macOS 14+",
        body: "انقل Duetoo.app لمجلد Applications. في نسخ البيتا قبل توثيق Apple، اضغط كليك يمين واختار Open مرة واحدة، وبعدين اسمح بصلاحيات Screen Recording و Accessibility.",
      },
      {
        title: "تثبيت تطبيق الأندرويد",
        body: `ثبّت النسخة من الدعوة (اختبار Google Play المغلق أو APK مباشر على ${demoDeviceName})، وخلي الجهازين على نفس Wi-Fi أو وصّل كابل USB-C.`,
      },
      {
        title: "اقتران مرة واحدة بـ QR أو PIN",
        body: "امسح كود QR من شريط الماك أو اكتب الرمز من 6 أرقام لربط الجهازين محليًا.",
      },
    ],
    joinCardTitle: "اطلب دعوة للبيتا",
    joinCardSubtitle: `سيب إيميلك ونوع التابلت — هنبعتلك لما الدفعة الجاية تفتح مع حجز خيار Pro للمؤسسين ($${pricing.founderPrice}).`,
    joinSubmitLabel: "انضم للبيتا",
  },
  guidesPage: {
    seoTitle: "الشروحات وأدلة الإعداد · Duetoo",
    seoDescription:
      "شروحات عملية قصيرة لتثبيت Duetoo وربط جهاز الماك بتابلت الأندرويد عبر USB-C أو Wi-Fi المحلي.",
    backHome: "الرجوع للرئيسية",
    eyebrow: "الشروحات",
    title: "أدلة الإعداد السريعة",
    subtitle: "خطوات قصيرة وعملية لتثبيت Duetoo وربط جهازيك.",
    guides: [
      {
        slug: "install-duetoo",
        badge: "دليل 01",
        title: "تثبيت Duetoo على الماك والأندرويد",
        summary: "المتطلبات الأساسية، صلاحيات الماك، وتثبيت APK على Huawei MatePad بدون خدمات جوجل.",
        steps: [
          `تطبيق الماك: يحتاج macOS ${versions.macos.minVersion}+ (Apple Silicon أو Intel). انقل Duetoo.app لمجلد Applications.`,
          "فعّل صلاحيات Screen Recording و Accessibility من System Settings ← Privacy & Security وأعد تشغيل التطبيق.",
          `تطبيق الأندرويد: يحتاج أندرويد ${versions.android.minVersion}+ (API ${versions.android.minSdk}+). ملف APK المباشر بيشتغل على ${demoDeviceName} بدون خدمات جوجل.`,
        ],
      },
      {
        slug: "pair-over-usb-c",
        badge: "دليل 02",
        title: "الربط عبر USB-C لأقل زمن استجابة",
        summary: "توصيل الماك وتابلت الأندرويد مباشرة بكابل USB-C.",
        steps: [
          "فعّل خيارات المطوّر (Developer Options) وتصحيح USB على تابلت الأندرويد.",
          "وصّل كابل بيانات USB-C بين الماك والتابلت ووافق على رسالة السماح على شاشة التابلت.",
          "افتح Duetoo على الجهازين واختار التوصيل عبر USB لتشغيل النفق المحلي.",
        ],
      },
      {
        slug: "pair-over-wifi",
        badge: "دليل 03",
        title: "الربط عبر Wi-Fi المحلي",
        summary: "توصيل لاسلكي على نفس شبكة 5 GHz بكود QR أو رمز من 6 أرقام.",
        steps: [
          "خلّي الماك وتابلت الأندرويد على نفس شبكة Wi-Fi المحلية (يفضّل 5 GHz).",
          "افتح Duetoo على الماك وافتح نافذة الاقتران عشان يظهر كود QR والرمز السداسي.",
          "امسح الكود من تطبيق الأندرويد (أو اكتب الرمز) لاعتماد الجهاز محليًا.",
        ],
      },
    ],
    betaCta: "انضم للبيتا لتجربة الخطوات",
  },
  privacyPage: {
    seoTitle: "سياسة الخصوصية (مسودة) · Duetoo",
    seoDescription: "مسودة سياسة الخصوصية لموقع وتطبيق Duetoo.",
    backHome: "الرجوع للرئيسية",
    draftNotice: "مسودة — TODO: مراجعة الصياغة وإضافة الكيان القانوني والدولة وبريد التواصل الرسمي قبل الإطلاق العام.",
    title: "سياسة الخصوصية",
    lastUpdated: "مسودة · آخر تحديث ديسمبر 2026",
    sections: [
      {
        heading: "1. الجهة المشغّلة",
        body: "TODO: أضف اسم الكيان القانوني أو المطوّر الفردي، الدولة/العنوان، وبريد التواصل الرسمي للخصوصية.",
      },
      {
        heading: "2. البيانات المحلية (الشاشة والملفات)",
        body: "Duetoo يبث صورة الشاشة ومدخلات التحكم والملفات المنقولة مباشرة بين جهاز الماك وتابلت الأندرويد عبر شبكتك المحلية أو كابل USB-C، دون تمرير محتوى الشاشة أو الملفات عبر خوادم Duetoo.",
      },
      {
        heading: "3. نماذج الموقع (البيتا وقائمة الانتظار والتصويت)",
        body: "عند إدخال بريدك الإلكتروني ونوع التابلت على الموقع، نستخدم البيانات فقط لإرسال دعوات البيتا المغلقة أو تنبيهات الإطلاق أو تسجيل تصويتك. TODO: تحديد مزوّد التخزين أو الـ webhook ومدة الاحتفاظ بالبيانات.",
      },
      {
        heading: "4. التواصل وحذف البيانات",
        body: "TODO: استبدل ببريد الدعم الرسمي لتمكين المستخدمين من طلب الاطلاع على بياناتهم أو حذفها في أي وقت.",
      },
    ],
  },
  termsPage: {
    seoTitle: "شروط الاستخدام (مسودة) · Duetoo",
    seoDescription: "مسودة شروط الاستخدام لنسخة البيتا المغلقة ورخص Duetoo.",
    backHome: "الرجوع للرئيسية",
    draftNotice: "مسودة — TODO: مراجعة الصياغة وإضافة الكيان القانوني والقانون الواجب التطبيق وبريد التواصل قبل الإطلاق العام.",
    title: "شروط الاستخدام",
    lastUpdated: "مسودة · آخر تحديث ديسمبر 2026",
    sections: [
      {
        heading: "1. الجهة المشغّلة والموافقة",
        body: "TODO: أضف اسم الكيان القانوني أو المطوّر الفردي والولاية القضائية. بانضمامك للبيتا أو شرائك رخصة، فإنك توافق على هذه المسودة.",
      },
      {
        heading: "2. نسخة البيتا المغلقة",
        body: "تطبيق Duetoo حاليًا في مرحلة بيتا مغلقة. الميزات الموسومة بـ Beta (مثل الكيبورد والماوس المشتركين والحافظة المشتركة) قد تتغير أو تحتوي على قيود معروفة أثناء التطوير.",
      },
      {
        heading: "3. شروط الرخصة (شراء مرة واحدة + تحديثات اختيارية)",
        body: "تمنحك الرخصة المدفوعة حق الاستخدام الشخصي لتفعيل تطبيق الماك على جهازي ماك كحد أقصى وربط أجهزة تابلت أندرويد متعددة للاستخدام الشخصي. يمكنك الاستمرار في استخدام النسخة الصادرة ضمن فترة التحديثات دون توقف، وتجديد التحديثات بعد السنة الأولى اختياري.",
      },
      {
        heading: "4. الاسترجاع والتواصل",
        body: `تشمل المشتريات المؤهلة ضمان استرجاع خلال ${pricing.refundWindowDays} يومًا لحالات عدم التوافق. TODO: إضافة تفاصيل مزوّد الدفع النهائي وبريد الدعم الرسمي.`,
      },
    ],
  },
  footer: {
    tagline: "شاشة تانية محلية بين الماك وتابلت الأندرويد.",
    guidesLabel: "الشروحات",
    betaLabel: "انضم للبيتا",
    privacyLabel: "الخصوصية",
    termsLabel: "الشروط",
    supportEmailLabel: "الدعم",
    supportTodoLabel: "الدعم (TODO: البريد)",
    whatsappLabel: "واتساب",
    copyright: `© ${new Date().getFullYear()} Duetoo.`,
    localPrivacyNote: "اقتران محلي مشفّر · بدون حسابات سحابية.",
  },
};
