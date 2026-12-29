import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "./types";

const { versions, pricing, demoDeviceName } = siteConfig;
const saveAmount = pricing.proPrice - pricing.founderPrice;

export const arDictionary: SiteDictionary = {
  locale: "ar",
  seo: {
    title: "duetoo — تابلت الأندرويد بتاعك بقى شاشة ثانية للماك",
    description:
      "مدّد شاشة الماك أو اعرضها كمرآة على تابلت أندرويد زي Huawei MatePad 11 عبر Wi-Fi المحلي أو USB-C. تحكم بالتابلت ونقل ملفات بدون حسابات سحابية.",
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
    badge: "البيتا المغلقة · باب التقديم مفتوح",
    headline: "تابلت الأندرويد بتاعك بقى شاشة ثانية للماك",
    headlineAccentParts: ["تابلت الأندرويد", "للماك"],
    subheadline:
      "مدّد شاشة الماك أو اعرضها كمرآة على التابلت اللي معاك عبر Wi-Fi المحلي أو USB-C، واسحب ملفاتك بين الجهازين — من غير حسابات أو اشتراكات إجبارية.",
    primaryCta: "انضم للبيتا",
    secondaryCta: "شوف الفيديو (37 ثانية)",
    trustChecks: [
      "بيشتغل بدون خدمات جوجل",
      "استرجاع خلال 14 يوم",
      `سعر المؤسسين $${pricing.founderPrice}`,
    ],
    nearbyPill: "تابلت أندرويد قريب منك",
    startLabel: "ابدأ",
    videoToggleFilm: "فيديو سريع (37 ثانية)",
    videoToggleTour: "صور التطبيق",
    soundOn: "كتم الصوت",
    soundOff: "شغّل الصوت",
    quickSteps: [
      {
        step: "01",
        title: "افتح duetoo على الجهازين",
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
    eyebrow: "من داخل duetoo",
    title: "لقطات من واجهة التحكم على الماك",
    subtitle: `صور مباشرة من duetoo v${versions.appVersion} أثناء التوصيل مع ${demoDeviceName}.`,
    recordingTodoLabel: "",
    items: [
      {
        id: "devices",
        label: "الأجهزة",
        caption: `بطاقة ${demoDeviceName} المتصل مع نوع الاتصال والأزرار السريعة وقائمة الأجهزة المقترنة.`,
        alt: `تبويب الأجهزة في duetoo على الماك ويعرض ${demoDeviceName} متصلًا عبر Wi-Fi`,
      },
      {
        id: "displays",
        label: "الشاشات",
        caption: "مساحة ترتيب الشاشات مع التبديل بين التمديد والمرآة وإعدادات الترميز.",
        alt: "تبويب الشاشات في duetoo على الماك ويعرض ترتيب الشاشة الداخلية والشاشة الخارجية",
      },
      {
        id: "filedrop",
        label: "نقل الملفات",
        caption: `قائمة نقل الملفات المباشرة أثناء إرسال صورة إلى ${demoDeviceName} على الشبكة المحلية.`,
        alt: `تبويب نقل الملفات في duetoo على الماك أثناء نقل صورة إلى ${demoDeviceName}`,
      },
    ],
  },
  features: {
    eyebrow: "المميزات الأساسية",
    title: "معمول عشان يجمع الماك مع تابلت الأندرويد",
    subtitle: "وظائف واضحة بتشتغل محليًا على شبكتك أو عبر كابل USB-C.",
    tabletChipsTitle: "عائلات التابلت المدعومة",
    items: [
      {
        id: "extend",
        tag: "Wi-Fi و USB-C",
        title: "مدّد شاشة الماك أو اعرضها كمرآة",
        description:
          "استخدم Huawei MatePad أو Samsung Galaxy Tab أو Xiaomi Pad أو Lenovo Tab كشاشة إضافية للماك، ووصّل كابل USB-C لزمن استجابة منخفض.",
        alt: "رسم يوضح ربط الماك وتابلت الأندرويد كشاشة ممتدة",
      },
      {
        id: "reverse",
        tag: "Pro",
        title: "عكس الشاشة — الأندرويد على الماك",
        description:
          "افتح شاشة التابلت في نافذة عائمة على الماك واتحكم فيها بالكيبورد والتراكباد بتاع الماك.",
        alt: "رسم يوضح شاشة تابلت عائمة فوق مكتب الماك",
      },
      {
        id: "filedrop",
        tag: "نقل محلي",
        title: "نقل الملفات بين الماك والأندرويد",
        description:
          "ابعت الصور وملفات PDF والمستندات بين الماك والأندرويد عبر اتصال محلي مشفّر. الملفات بتتحفظ في Downloads/duetoo.",
        alt: "أيقونات PDF و JPG و DOCX تمثّل النقل المحلي للملفات",
      },
      {
        id: "license",
        tag: "بدون سحابة",
        title: "بيشتغل بدون إنترنت بعد التفعيل",
        description:
          "اقتران محلي بكود QR أو رمز من 6 أرقام. التفعيل بيحصل مرة واحدة على الماك وبيغطي جهازي ماك شخصيين.",
        alt: "صناديق رمز الاقتران المحلي من 6 أرقام",
      },
    ],
    betaStripTitle: "قيد الاختبار حاليًا",
    betaStripItems: [
      {
        name: "الكيبورد والماوس المشتركين",
        badge: "قيد الاختبار",
        description: "حرّك مؤشر الماك من طرف الشاشة للتابلت. الميزة لسه بتتثبّت.",
      },
      {
        name: "الحافظة المشتركة",
        badge: "قيد الاختبار",
        description: "انسخ النص بين الماك والأندرويد. لسه تحت الاختبار على مختلف الأجهزة.",
      },
    ],
  },
  comparison: {
    eyebrow: "المقارنة",
    title: "فين مكان duetoo بين البدائل؟",
    subtitle: "مقارنة واضحة لو مكتبك بيجمع ماك بوك مع تابلت أندرويد.",
    swipeHint: "اسحب يمين أو شمال عشان تشوف كل الأعمدة",
    columns: {
      feature: "الميزة",
      sidecar: "Apple Sidecar",
      phoneLink: "Microsoft Phone Link",
      ecosystems: "أنظمة الشركات (هواوي / سامسونج / شاومي)",
      duetoo: "duetoo",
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
        feature: "تمديد الشاشة",
        sidecar: { status: "yes", text: "آيباد فقط" },
        phoneLink: { status: "no", text: "عرض تطبيقات فقط" },
        ecosystems: { status: "partial", text: "محصور بلابتوب الشركة" },
        duetoo: { status: "yes", text: "Wi-Fi و USB-C بزمن استجابة منخفض" },
      },
      {
        feature: "عكس الشاشة (أندرويد ← ماك)",
        sidecar: { status: "no", text: "غير مدعوم" },
        phoneLink: { status: "partial", text: "ويندوز فقط" },
        ecosystems: { status: "partial", text: "لابتوب الشركة فقط" },
        duetoo: { status: "yes", text: "نافذة عائمة على الماك (Pro)" },
      },
      {
        feature: "نقل الملفات",
        sidecar: { status: "partial", text: "AirDrop (أجهزة آبل فقط)" },
        phoneLink: { status: "partial", text: "ويندوز فقط" },
        ecosystems: { status: "partial", text: "نفس الماركة فقط" },
        duetoo: { status: "yes", text: "نقل محلي بين الماك والأندرويد" },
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
        sidecar: { status: "partial", text: "مشمول مع الآيباد" },
        phoneLink: { status: "partial", text: "يشترط ويندوز" },
        ecosystems: { status: "no", text: "يشترط لابتوب من نفس الماركة" },
        duetoo: {
          status: "yes",
          text: `شراء مرة واحدة يبدأ من $${pricing.standardPrice}`,
        },
      },
    ],
    candidNote:
      "عندك ماك حديث وآيباد على نفس حساب Apple؟ ميزة Apple Sidecar مناسبة ليك. duetoo معمول لأجهزة الماك مع تابلت الأندرويد.",
  },
  pricing: {
    eyebrow: "الأسعار",
    title: "ادفع مرة واحدة، والنسخة بتاعتك",
    subtitle:
      "مفيش اشتراكات إجبارية. تحديثات السنة الأولى مشمولة — والتجديد بعد كده اختياري.",
    scarcityZeroSold: `عرض المؤسسين لأول ${pricing.founderCap} رخصة فقط`,
    scarcityWithSold: `اتحجز ${pricing.soldCount} من أصل ${pricing.founderCap} رخصة مؤسسين · متبقي ${pricing.remainingCount}`,
    paymentMethods: ["البطاقات", "Apple Pay", "STC Pay", "InstaPay", "PayPal"],
    betaTier: {
      id: "beta",
      name: "البيتا",
      badge: "بالدعوة",
      tagline: "بيتا مغلقة 14 يوم للمختبرين المدعوين على الماك والأندرويد.",
      priceLabel: "دعوة",
      priceNote: "14 يوم · مفيش تحميل عام",
      features: [
        "تطبيق الماك + تطبيق التابلت",
        "اقتران عبر Wi-Fi و USB-C",
        "APK مباشر للأجهزة بدون خدمات جوجل",
      ],
      cta: "انضم للبيتا",
    },
    tiers: [
      {
        id: "standard",
        name: "Standard",
        tagline: "للاستخدام اليومي كشاشة تانية عبر Wi-Fi و USB-C.",
        priceUsd: pricing.standardPrice,
        priceNote: "مرة واحدة · احتفظ بالنسخة دي",
        renewalNote: `تحديثات سنة مشمولة · تجديد اختياري $${pricing.standardRenewalPrice}/سنة`,
        features: [
          "تمديد شاشة الماك وعرضها كمرآة عبر Wi-Fi و USB-C",
          "نقل الملفات بين الماك والأندرويد",
          "الحافظة المشتركة (قيد الاختبار)",
          "جهازي ماك + أجهزة تابلت أندرويد متعددة للاستخدام الشخصي",
          "دعم Huawei MatePad بدون خدمات جوجل",
        ],
        cta: `احجز Standard — $${pricing.standardPrice}`,
      },
      {
        id: "pro",
        name: "Pro",
        badge: `عرض المؤسسين · أول ${pricing.founderCap}`,
        saveBadge: `وفّر $${saveAmount}`,
        tagline: "تحكم كامل بالاتجاهين ودعم أكتر من تابلت.",
        priceUsd: pricing.founderPrice,
        regularPriceUsd: pricing.proPrice,
        priceNote: `سعر المؤسسين مرة واحدة (بدل $${pricing.proPrice})`,
        renewalNote: `تحديثات مجانية لحد إطلاق Windows Host · وبعدها $${pricing.proRenewalPrice}/سنة اختياري`,
        features: [
          "كل مميزات باقة Standard",
          "عكس الشاشة مع تحكم بالماوس والكيبورد",
          "الكيبورد والماوس المشتركين (قيد الاختبار)",
          "استخدام التابلت ككاميرا ومايك للماك",
          "أكتر من تابلت شغالين في نفس الوقت",
        ],
        comingLaterLabel: "لاحقًا",
        comingLater: ["نسخة Windows Host أول ما تنزل"],
        cta: `احجز Pro للمؤسسين — $${pricing.founderPrice}`,
      },
    ],
    modelNote:
      "لما فترة التحديثات تخلص، النسخة المثبّتة عندك بتكمل شغل بدون إنترنت، وتجديد التحديثات اختياري تمامًا.",
    refundHeadline: `ضمان استرجاع خلال ${pricing.refundWindowDays} يوم`,
    refundBody:
      "لو duetoo ما اشتغلش كويس على الماك وتابلت الأندرويد عندك خلال 14 يوم من الشراء، تواصل معانا بإيصال الدفع عشان تسترجع المبلغ.",
    specsTitle: "المتطلبات",
    specs: {
      macosLabel: "الماك",
      macosValue: `macOS ${versions.macos.minVersion.replace(/\.0$/, "")} أو أحدث · Apple Silicon و Intel`,
      androidLabel: "التابلت",
      androidValue: `أندرويد ${versions.android.minVersion} أو أحدث · بدون خدمات جوجل`,
      versionLabel: "الإصدار",
      versionValue: `duetoo v${versions.appVersion} · بيتا مغلقة`,
      licenseLabel: "الرخصة",
      signingLabel: "توقيع macOS",
      signingNotarized: "موقّع وموثّق من Apple",
      signingUnsignedBadge: "نسخة وصول مبكر (قبل التوثيق)",
      signingUnsignedToggle: "إزاي تفتح التطبيق أول مرة مع Gatekeeper",
      signingUnsignedExplanation:
        "توثيق Apple Developer لسه جاري للإصدار العام. في البيتا المغلقة، اضغط كليك يمين على Duetoo.app واختار Open مرة واحدة، وبعدين اسمح بصلاحيات Screen Recording و Accessibility من إعدادات النظام.",
      tabletsTitle: "عائلات التابلت",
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
        whatsappPrefill: `أهلًا duetoo، عايز أحجز باقة Standard ($${pricing.standardPrice} مرة واحدة).`,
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
        whatsappPrefill: `أهلًا duetoo، عايز أحجز باقة Pro للمؤسسين ($${pricing.founderPrice} مرة واحدة).`,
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
      instantDeliveryNote: "تسليم تلقائي على الإيميل · من غير حساب duetoo.",
      refundReminder: `مشمول بضمان استرجاع خلال ${pricing.refundWindowDays} يوم.`,
    },
  },
  makerAndProof: {
    makerEyebrow: "عن المطوّر",
    makerTitle: "مطوّر مستقل بيبني الأداة اللي كان محتاجها",
    makerBody: "",
    makerNamePlaceholder: "",
    makerRolePlaceholder: "",
    proofEyebrow: "آراء مختبري البيتا",
    proofTitle: "تجارب حقيقية من مستخدمي البيتا",
    proofPlaceholder: "",
  },
  betaAndVote: {
    closing: {
      eyebrow: "البيتا المغلقة",
      title: "معاك ماك بوك وتابلت أندرويد؟ انضم للبيتا.",
      description:
        "مفيش تحميل عام حاليًا. اطلب دعوة للبيتا المغلقة لمدة 14 يوم للماك والأندرويد (اختبار Google Play المغلق أو APK مباشر لأجهزة Huawei MatePad).",
      perks: [
        "الدعوات بتتبعت في دفعات صغيرة",
        "مجرّب على macOS 14+ وأندرويد 8.0+",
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
        question: "أقدر أحمّل duetoo دلوقتي فورًا؟",
        answer:
          "لأ، مفيش تحميل عام حاليًا. duetoo في مرحلة بيتا مغلقة لمدة 14 يوم — سجّل إيميلك ونوع التابلت في صفحة البيتا وهنبعتلك الدعوة في الدفعة الجاية.",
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
          "الاتنين حاليًا قيد الاختبار لحد ما تتثبّت كل الحالات على مختلف أجهزة الأندرويد. التركيز الأساسي دلوقتي على تمديد الشاشة وعكس الشاشة ونقل الملفات.",
      },
      {
        question: "إيه اللي يحصل لو ما اشتغلش كويس على التابلت بتاعي؟",
        answer: `المشتريات مشمولة بضمان استرجاع خلال ${pricing.refundWindowDays} يوم لو ظهرت مشكلة توافق ما اتقدرتش تتحل.`,
      },
    ],
  },
  betaPage: {
    seoTitle: "انضم للبيتا المغلقة ودليل الإعداد · duetoo",
    seoDescription:
      "اطلب دعوة للبيتا المغلقة لتطبيق duetoo لمدة 14 يوم على macOS وتابلت الأندرويد (Huawei MatePad و Galaxy Tab و Xiaomi Pad و Lenovo Tab).",
    backHome: "الرجوع لصفحة duetoo الرئيسية",
    eyebrow: "البيتا المغلقة",
    title: "انضم لبيتا duetoo لمدة 14 يوم",
    subtitle: `مفيش تحميل عام حاليًا. اطلب دعوة لنسخة macOS ${versions.macos.minVersion}+ وأندرويد ${versions.android.minVersion}+ (${demoDeviceName} وأجهزة أندرويد تانية).`,
    availabilityNotice:
      "تنويه البيتا المغلقة: النسخ بتتبعت للمشاركين المدعوين عبر الإيميل فقط. مفيش روابط تحميل عامة شغالة حاليًا.",
    channelsTitle: "مسارات التوزيع (بالدعوة فقط)",
    channels: {
      macDmg: {
        title: "تطبيق الماك",
        badge: `macOS ${versions.macos.minVersion}+ · Apple Silicon و Intel`,
        description:
          "تطبيق شريط القوائم على الماك لتمديد/عكس الشاشة ونقل الملفات.",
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
    seoTitle: "الشروحات وأدلة الإعداد · duetoo",
    seoDescription:
      "شروحات عملية قصيرة لتثبيت duetoo وربط جهاز الماك بتابلت الأندرويد عبر USB-C أو Wi-Fi المحلي.",
    backHome: "الرجوع للرئيسية",
    eyebrow: "الشروحات",
    title: "أدلة الإعداد السريعة",
    subtitle: "خطوات قصيرة وعملية لتثبيت duetoo وربط جهازيك.",
    guides: [
      {
        slug: "install-duetoo",
        badge: "دليل 01",
        title: "تثبيت duetoo على الماك والأندرويد",
        summary: "المتطلبات الأساسية، صلاحيات الماك، وتثبيت APK على Huawei MatePad بدون خدمات جوجل.",
        steps: [
          `تطبيق الماك: يحتاج macOS ${versions.macos.minVersion}+ (Apple Silicon أو Intel). انقل Duetoo.app لمجلد Applications.`,
          "فعّل صلاحيات Screen Recording و Accessibility من System Settings ← Privacy & Security وأعد تشغيل التطبيق.",
          `تطبيق الأندرويد: يحتاج أندرويد ${versions.android.minVersion}+. ملف APK المباشر بيشتغل على ${demoDeviceName} بدون خدمات جوجل.`,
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
          "افتح duetoo على الجهازين واختار التوصيل عبر USB لتشغيل النفق المحلي.",
        ],
      },
      {
        slug: "pair-over-wifi",
        badge: "دليل 03",
        title: "الربط عبر Wi-Fi المحلي",
        summary: "توصيل لاسلكي على نفس شبكة 5 GHz بكود QR أو رمز من 6 أرقام.",
        steps: [
          "خلّي الماك وتابلت الأندرويد على نفس شبكة Wi-Fi المحلية (يفضّل 5 GHz).",
          "افتح duetoo على الماك وافتح نافذة الاقتران عشان يظهر كود QR والرمز السداسي.",
          "امسح الكود من تطبيق الأندرويد (أو اكتب الرمز) لاعتماد الجهاز محليًا.",
        ],
      },
    ],
    betaCta: "انضم للبيتا لتجربة الخطوات",
  },
  privacyPage: {
    seoTitle: "سياسة الخصوصية (مسودة) · duetoo",
    seoDescription: "مسودة سياسة الخصوصية لموقع وتطبيق duetoo.",
    backHome: "الرجوع للرئيسية",
    draftNotice:
      "مسودة — سيتم استكمال الكيان القانوني والدولة وبريد التواصل الرسمي قبل الإطلاق العام.",
    title: "سياسة الخصوصية",
    lastUpdated: "مسودة · آخر تحديث ديسمبر 2026",
    sections: [
      {
        heading: "1. الجهة المشغّلة",
        body: "تفاصيل الجهة المشغّلة (الكيان أو المطوّر الفردي، العنوان/الدولة، وبريد الخصوصية) هتتنشر قبل الإطلاق العام.",
      },
      {
        heading: "2. البيانات المحلية (الشاشة والملفات)",
        body: "duetoo يبث صورة الشاشة ومدخلات التحكم والملفات المنقولة مباشرة بين جهاز الماك وتابلت الأندرويد عبر شبكتك المحلية أو كابل USB-C، دون تمرير محتوى الشاشة أو الملفات عبر خوادم duetoo.",
      },
      {
        heading: "3. نماذج الموقع (البيتا وقائمة الانتظار والتصويت)",
        body: "عند إدخال بريدك الإلكتروني ونوع التابلت على الموقع، نستخدم البيانات فقط لإرسال دعوات البيتا المغلقة أو تنبيهات الإطلاق أو تسجيل تصويتك. تفاصيل مزوّد التخزين ومدة الاحتفاظ هتتحدد قبل الإطلاق العام.",
      },
      {
        heading: "4. التواصل وحذف البيانات",
        body: "بريد الدعم لطلبات الاطلاع أو الحذف هيتنشر لما يتوفر. لحد وقتها استخدم قنوات التواصل الظاهرة على الموقع عند تفعيلها.",
      },
    ],
  },
  termsPage: {
    seoTitle: "شروط الاستخدام (مسودة) · duetoo",
    seoDescription: "مسودة شروط الاستخدام لنسخة البيتا المغلقة ورخص duetoo.",
    backHome: "الرجوع للرئيسية",
    draftNotice:
      "مسودة — سيتم استكمال الكيان القانوني والقانون الواجب التطبيق وبريد التواصل قبل الإطلاق العام.",
    title: "شروط الاستخدام",
    lastUpdated: "مسودة · آخر تحديث ديسمبر 2026",
    sections: [
      {
        heading: "1. الجهة المشغّلة والموافقة",
        body: "بانضمامك للبيتا أو شرائك رخصة، فإنك توافق على هذه المسودة. اسم الجهة المشغّلة والولاية القضائية هيتنشروا قبل الإطلاق العام.",
      },
      {
        heading: "2. نسخة البيتا المغلقة",
        body: "تطبيق duetoo حاليًا في مرحلة بيتا مغلقة. الميزات قيد الاختبار (مثل الكيبورد والماوس المشتركين والحافظة المشتركة) قد تتغير أو تحتوي على قيود معروفة أثناء التطوير.",
      },
      {
        heading: "3. شروط الرخصة (شراء مرة واحدة + تحديثات اختيارية)",
        body: "تمنحك الرخصة المدفوعة حق الاستخدام الشخصي لتفعيل تطبيق الماك على جهازي ماك كحد أقصى وربط أجهزة تابلت أندرويد متعددة للاستخدام الشخصي. يمكنك الاستمرار في استخدام النسخة الصادرة ضمن فترة التحديثات دون توقف، وتجديد التحديثات بعد السنة الأولى اختياري.",
      },
      {
        heading: "4. الاسترجاع والتواصل",
        body: `تشمل المشتريات المؤهلة ضمان استرجاع خلال ${pricing.refundWindowDays} يومًا لحالات عدم التوافق. تفاصيل مزوّد الدفع النهائي وبريد الدعم الرسمي هتتنشر قبل الإطلاق العام.`,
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
    supportTodoLabel: "الدعم",
    whatsappLabel: "واتساب",
    copyright: `© ${new Date().getFullYear()} duetoo.`,
    localPrivacyNote: "اقتران محلي مشفّر · بدون حسابات سحابية.",
  },
};
