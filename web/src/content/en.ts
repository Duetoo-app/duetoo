import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "./types";

const { versions, pricing } = siteConfig;

export const enDictionary: SiteDictionary = {
  locale: "en",
  seo: {
    title: "duetoo — Turn Any Android Tablet Into a Second Screen for Your Mac",
    description:
      "Use your Huawei MatePad, Samsung Galaxy Tab, Xiaomi Pad, or Lenovo Tab as a true extended Mac screen over Wi-Fi or USB. Reverse Cast, File Drop, buy once with zero forced subscriptions.",
    ogTitle: "duetoo — MacBook ↔ Any Android Tablet",
    ogDescription:
      "Extend your Mac screen to any Android tablet, control Android from your Mac, and drag & drop files locally. No subscriptions.",
  },
  nav: {
    demo: "Try Live",
    features: "How It Works",
    compare: "Compare",
    pricing: "Pricing",
    beta: "Beta",
    cta: "Get Early Access",
    switchLangLabel: "العربية",
    switchLangHref: "/ar",
  },
  hero: {
    badge: "macOS ↔ Any Android Tablet or Phone · Local Wi-Fi & USB-C",
    headline: "Mac + Android.",
    headlineAccent: "Finally one workspace.",
    subheadline:
      "Extend your Mac desktop onto any Android tablet, control your phone right inside macOS, share your mouse, and drop files locally in one move — zero cloud accounts, zero monthly fees.",
    primaryCta: `Founder Offer — Pro $${pricing.founderPrice}`,
    secondaryCta: "Try Interactive Desk",
    trustLine: `macOS ${versions.macos.minVersion}+ · Android ${versions.android.minVersion}+ · Works on Huawei MatePad without Google services`,
    clips: {
      reel: "Full Overview (10s)",
      extend: "1. Extend Mac Screen",
      reverseDrop: "2. Control Android & Drop Files",
    },
    quickSteps: [
      {
        step: "01",
        title: "Open on Mac & Android",
        detail: "Lightweight Mac menu-bar app + free Android receiver (Play Store or direct APK).",
      },
      {
        step: "02",
        title: "Connect by Wi-Fi or USB",
        detail: "Scan the local QR code over Wi-Fi, or plug in any USB-C cable for zero lag.",
      },
      {
        step: "03",
        title: "Work across two screens",
        detail: "Extend your Mac desktop, control Android on Mac, and drag files both ways.",
      },
    ],
  },
  demo: {
    eyebrow: "Interactive Sandbox",
    title: "Test all three modes yourself.",
    subtitle:
      "Click between Extend Screen, Reverse Cast, and File Drop to see how your Mac and Android tablet work together.",
    macLabel: "MacBook Pro · Host",
    tabletLabel: "Android Tablet · MatePad / Galaxy Tab",
    connectionPill: "Local Encrypted Connection · 60 fps",
    modes: {
      extend: {
        tab: "Extend Screen",
        badge: "Real Second Mac Display",
        caption:
          "Your Android tablet becomes an extra Mac monitor. Slide any app or code window right across the edge.",
        actionButton: "Slide Window Across",
        activeStateLabel: "Extended Mac Screen Active",
      },
      reverse: {
        tab: "Reverse Cast",
        badge: "Android Screen on Your Mac",
        caption:
          "Open your Android screen in a clean floating window on your Mac and reply using your Mac keyboard & trackpad.",
        actionButton: "Type From Mac Keyboard",
        activeStateLabel: "Floating Window · Auto-hide Bar",
      },
      filedrop: {
        tab: "File Drop",
        badge: "Instant Drag & Drop",
        caption:
          "Drop photos, PDFs, or slides straight between Mac and Android. Saved automatically to Downloads/Duetoo.",
        actionButton: "Drop Sample File",
        activeStateLabel: "Saved to Downloads/Duetoo",
      },
    },
    mockUi: {
      macWindowTitle: "Workspace — macOS",
      macCodeTitle: "Project_Slides.pdf",
      tabletReadyLabel: "Extended Mac Desktop · 2560×1600 HiDPI",
      reverseWindowTitle: "Duetoo — Android Screen",
      reverseChromeHint: "Top bar hides when cursor leaves",
      reverseReplyPlaceholder: "Type with your Mac keyboard…",
      reverseReplySent: "Sent from MacBook keyboard ✓",
      fileName: "Architecture_Deck_v3.pdf",
      fileSize: "18.4 MB",
      fileDropPrompt: "Click to send directly over local link",
      fileSavedToastTitle: "File received instantly",
      fileSavedToastPath: "Saved to Downloads/Duetoo",
    },
  },
  features: {
    eyebrow: "What You Get",
    title: "One desk. Two screens. Zero friction.",
    subtitle:
      "Everything Apple Sidecar left out for Android owners — explained simply.",
    items: [
      {
        id: "extend",
        tag: "Wi-Fi or USB Cable",
        title: "Extend Your Mac to Any Android Tablet",
        description:
          "Use Huawei MatePad, Samsung Galaxy Tab, Xiaomi Pad, or Lenovo Tab as a smooth 60fps second Mac monitor — wirelessly on Wi-Fi or plugged in via USB-C.",
      },
      {
        id: "reverse",
        tag: "Android Inside macOS",
        title: "Reverse Cast: Control Android From Mac",
        description:
          "Keep your hands on your MacBook. View and control your Android phone or tablet inside a sleek floating macOS window with auto-hiding controls.",
      },
      {
        id: "filedrop",
        tag: "No Cloud · No Cables Needed",
        title: "Drag & Drop Files Both Ways",
        description:
          "Drop photos, PDFs, or videos between Mac and Android in seconds. Files land neatly in Downloads/Duetoo without uploading anything to the internet.",
      },
      {
        id: "license",
        tag: "Buy Once · Own Forever",
        title: "No Accounts. No Forced Subscriptions.",
        description:
          "Activate once on up to 2 personal Macs and connect unlimited Android tablets. Buy once and keep your version forever — works 100% offline after activation.",
      },
    ],
  },
  comparison: {
    eyebrow: "Honest Comparison",
    title: "Why duetoo exists.",
    subtitle:
      "A clear look at your options when you own a MacBook and an Android tablet.",
    columns: {
      feature: "Capability",
      sidecar: "Apple Sidecar",
      phoneLink: "Microsoft Phone Link",
      ecosystems: "Brand Ecosystems (Huawei / Samsung / Xiaomi)",
      duetoo: "duetoo",
    },
    rows: [
      {
        feature: "Works on macOS",
        sidecar: { status: "yes", text: "Built into Mac" },
        phoneLink: { status: "no", text: "Windows PC only" },
        ecosystems: { status: "no", text: "Windows laptops only" },
        duetoo: { status: "yes", text: `Native Mac app (macOS ${versions.macos.minVersion}+)` },
      },
      {
        feature: "Works with Android Tablets",
        sidecar: { status: "no", text: "iPad only" },
        phoneLink: { status: "partial", text: "Select devices only" },
        ecosystems: { status: "partial", text: "Same-brand laptop required" },
        duetoo: { status: "yes", text: "Any Android 8.0+ & HarmonyOS" },
      },
      {
        feature: "True Extend Display",
        sidecar: { status: "yes", text: "Yes (iPad only)" },
        phoneLink: { status: "no", text: "App mirroring only" },
        ecosystems: { status: "yes", text: "Locked to brand laptop" },
        duetoo: { status: "yes", text: "60fps HiDPI (Wi-Fi & USB)" },
      },
      {
        feature: "Reverse Cast (Android → Mac)",
        sidecar: { status: "no", text: "Not supported" },
        phoneLink: { status: "partial", text: "Windows only" },
        ecosystems: { status: "partial", text: "Brand laptop only" },
        duetoo: { status: "yes", text: "Floating Mac window + control" },
      },
      {
        feature: "Drag & Drop Files",
        sidecar: { status: "partial", text: "AirDrop (Apple only)" },
        phoneLink: { status: "partial", text: "Windows only" },
        ecosystems: { status: "partial", text: "Same brand only" },
        duetoo: { status: "yes", text: "Direct local Mac ⇄ Android" },
      },
      {
        feature: "No Single-Account Lock-In",
        sidecar: { status: "no", text: "Requires same Apple ID" },
        phoneLink: { status: "no", text: "Requires Microsoft login" },
        ecosystems: { status: "no", text: "Requires vendor cloud login" },
        duetoo: { status: "yes", text: "100% local · Zero accounts" },
      },
      {
        feature: "Pricing Model",
        sidecar: { status: "yes", text: "Free (requires iPad)" },
        phoneLink: { status: "yes", text: "Free (requires Windows)" },
        ecosystems: { status: "no", text: "Requires buying brand PC" },
        duetoo: { status: "yes", text: `Buy once · From $${pricing.standardPrice} (Pro Founder $${pricing.founderPrice})` },
      },
    ],
    candidNote:
      "Using a recent Mac + iPad on the same Apple Account? Free Apple Sidecar is already great for you. duetoo is built for everyone Apple and Microsoft left out.",
  },
  pricing: {
    eyebrow: "Open Beta & Transparent Pricing",
    title: "60 days free. Then $2/mo or own it forever.",
    subtitle:
      "Start with 60 full days free (no credit card, all Pro features & updates included) for our first 1,000 Open Beta users. After 60 days, choose painless $2/mo micro-pricing or lock in a one-time Founder license.",
    offerBadge: "Open Beta — First 1,000 Users",
    planName: "duetoo Pro · Beta Founder License",
    oneTimeLabel: "one-time payment · updates included until Windows Host launches",
    regularPricePrefix: "Regular price",
    scarcityZeroSold: `Exclusive to our first ${pricing.betaUserCap.toLocaleString()} Open Beta users`,
    scarcityWithSold: `${pricing.soldCount} of ${pricing.founderCap} founder licenses claimed · ${pricing.remainingCount} remaining`,
    ctaWaitlist: `Reserve Pro Founder — $${pricing.founderPrice}`,
    ctaBuyNow: `Get Pro Founder — $${pricing.founderPrice}`,
    paymentMethodsHint: "Cards · Apple Pay · STC Pay Card · InstaPay · PayPal",
    modelNote:
      "Try everything free for 60 days with zero card required. When your 60 days end, pick the plan that fits you — no hidden fees, no surprise charges.",
    tiers: [
      {
        id: "standard",
        name: "Annual Micro Pass",
        tagline: "Every Pro feature & every update for less than a coffee a month.",
        priceNote: `billed $${pricing.annualBilledPrice}/year (or $${pricing.monthlyPrice}/mo monthly)`,
        renewalNote: "Starts only after your 60 free Open Beta days · cancel anytime",
        features: [
          "All Pro features & every new update included",
          "60fps Extended & Mirror macOS (Wi-Fi + USB-C)",
          "Reverse Cast, Shared Clipboard & File Drop",
          "2 Macs + unlimited personal Android tablets",
          "Huawei MatePad ready (zero Google services)",
        ],
        cta: `Reserve $${pricing.annualMonthlyPrice}/mo Pass`,
      },
      {
        id: "pro",
        name: "Beta Founder Lifetime",
        badge: `Beta Exclusive · $${pricing.founderPrice} (regular $${pricing.proPrice})`,
        tagline: "Prefer no recurring payments? Own Pro forever at our Beta Founder price.",
        priceNote: `one-time payment (regular $${pricing.proPrice})`,
        renewalNote: `Updates free until Windows Host launches · optional $${pricing.proRenewalPrice}/yr after`,
        features: [
          "Everything in Annual Micro Pass — pay once",
          "Reverse Cast with full mouse & keyboard control",
          "Shared Keyboard & Mouse across devices",
          "Android Webcam & Mic for macOS",
          "Multi-tablet simultaneous displays",
          "Windows Host included when Phase 2 launches",
        ],
        cta: `Lock In $${pricing.founderPrice} Founder Lifetime`,
      },
    ],
    includedBullets: [
      `Start with ${pricing.betaFreeDays} days 100% free (no credit card) for our first ${pricing.betaUserCap.toLocaleString()} Open Beta users`,
      "Extend macOS over local Wi-Fi or zero-lag USB-C cable",
      "Reverse Cast floating window & direct Mac ⇄ Android File Drop",
      `Hardware-bound key for ${pricing.devicesPerLicense.en} (Android APK is free)`,
      "Works on Huawei MatePad (no Google services needed) & all Android tablets",
      "Works 100% offline after one-time Mac activation",
    ],
    refundHeadline: `${pricing.refundWindowDays}-Day Compatibility Refund Guarantee`,
    refundBody:
      "If duetoo doesn’t run smoothly on your Mac and Android tablet within 14 days, message us with your receipt for a full refund.",
    specsTitle: "Verified System Specs & Trust Details",
    specs: {
      macosLabel: "macOS Host",
      macosValue: `macOS ${versions.macos.minVersion}+ (${versions.macos.codename}) · Apple Silicon (arm64) & Intel (x86_64)`,
      androidLabel: "Android Guest (Free APK)",
      androidValue: `Android ${versions.android.minVersion}+ (minSdk ${versions.android.minSdk}) · Zero Google Play Services required`,
      versionLabel: "Current Release",
      versionValue: `Duetoo v${versions.appVersion} (macOS DMG + Universal Android APK)`,
      licenseLabel: "License Protection",
      signingLabel: "macOS Signing Status",
      signingNotarized: "Signed & Notarized by Apple",
      signingUnsignedBadge: "Early Access Build (Pre-Notarization)",
      signingUnsignedToggle: "How first-launch works on macOS Gatekeeper",
      signingUnsignedExplanation:
        "Apple Developer notarization is in progress for general release. During early access, right-click Duetoo.app → click Open once on first launch, then allow Screen Recording & Accessibility in System Settings.",
      tabletsTitle: "Tested Tablet Families",
    },
  },
  checkout: {
    closeLabel: "Close checkout drawer",
    offerSummary: `Pro Founder Offer · $${pricing.founderPrice} one-time (regular $${pricing.proPrice})`,
    waitlist: {
      title: `Reserve your $${pricing.founderPrice} Pro Founder License`,
      subtitle:
        `Lock in Pro for $${pricing.founderPrice} (instead of $${pricing.proPrice}) with updates free until Windows Host launches. We’ll send your direct checkout link as soon as your batch opens — no account sign-up needed.`,
      emailLabel: "Email address",
      emailPlaceholder: "you@domain.com",
      tabletLabel: "Your Android tablet family",
      tabletOptions: [
        { value: "huawei_matepad", label: "Huawei MatePad (HarmonyOS / non-GMS)" },
        { value: "samsung_galaxy_tab", label: "Samsung Galaxy Tab" },
        { value: "xiaomi_redmi_pad", label: "Xiaomi / Redmi Pad" },
        { value: "lenovo_tab", label: "Lenovo Tab" },
        { value: "other_android", label: "Other Android Tablet / Phone" },
      ],
      submitButton: `Lock In $${pricing.founderPrice} Pro Founder Spot`,
      submittingButton: "Reserving…",
      successTitle: "Founder spot reserved.",
      successBody:
        `Your email and tablet model are saved for your 60-Day Free Open Beta + locked-in $${pricing.founderPrice} Founder pricing.`,
      errorGeneric: "Please enter a valid email address and try again.",
    },
    manual: {
      title: `Get Your $${pricing.founderPrice} Pro Founder License`,
      subtitle:
        "No account creation required. Pick the easiest payment method in your country:",
      methodsLabel: `1. Choose how you’d like to pay ($${pricing.founderPrice} one-time)`,
      cardCta: "Pay by Card / Apple Pay (Global & Gulf / STC Pay Card)",
      cardSubnote: "Works worldwide with Visa, Mastercard, Apple Pay & Saudi STC Pay cards.",
      instapayTitle: "InstaPay Instant Transfer (Egypt)",
      instapayCopy: "Copy InstaPay",
      instapayCopied: "Copied ✓",
      instapayOpenApp: "Open InstaPay Link",
      paypalCta: `Pay $${pricing.founderPrice} via PayPal`,
      directTransferNote:
        "Prefer STC Pay / local transfer in your country? Tap WhatsApp below and we’ll send the direct transfer detail immediately.",
      step2Title: "2. Send payment screenshot on WhatsApp",
      step2Body:
        "Tap below to open WhatsApp with a pre-filled message and attach your transfer screenshot.",
      step2WhatsappCta: "Send Receipt on WhatsApp",
      step2EmailFallback: "Send Receipt via Email",
      step3Title: "3. Receive your personal Mac License Key in <1 hour",
      step3Body:
        "You’ll receive your personal activation key (valid for 2 Macs + unlimited Android tablets) along with the macOS DMG & Android APK.",
      whatsappPrefill:
        `Hi duetoo! I’d like to activate my $${pricing.founderPrice} Pro Founder License (attaching my payment receipt / requesting local transfer details).`,
      noAccountNote: "Zero card data stored on our site · 14-day full refund guarantee.",
    },
    mor: {
      title: `Instant Founder Checkout — $${pricing.founderPrice}`,
      subtitle:
        "Pay securely with Card or Apple Pay (including STC Pay Visa/mada cards). Your personal Mac license key and download links arrive automatically right after checkout.",
      cta: `Continue to Secure Checkout — $${pricing.founderPrice}`,
      instantDeliveryNote: "Instant automated license key delivery · Zero account sign-up.",
      refundReminder: `Backed by our ${pricing.refundWindowDays}-day hardware compatibility refund guarantee.`,
    },
  },
  betaAndVote: {
    beta: {
      eyebrow: "60-Day Free Open Beta",
      title: "Own a MacBook + Android tablet? Use it free for 60 days.",
      description:
        `Join our 60-day Free Open Beta (first 1,000 users, no credit card) across Google Play, direct Huawei MatePad APK, and macOS DMG — with every new update included and locked-in $${pricing.founderPrice} Founder pricing.`,
      perks: [
        "60 full days free · No credit card · Every Pro feature & update included",
        "Direct APK for Huawei MatePad (HarmonyOS) + Google Play + macOS 14+ DMG",
        `Guaranteed $${pricing.annualMonthlyPrice}/mo Pass or $${pricing.founderPrice} Founder Lifetime after Beta`,
      ],
      cta: "Join 60-Day Open Beta & Setup Guide",
    },
    vote: {
      eyebrow: "Next Platform Vote",
      title: "Which platform should we build next?",
      subtitle:
        "macOS ↔ Android is ready. Vote in one tap to pick what comes next.",
      options: {
        windows_host: {
          title: "Windows Host",
          subtitle: "Windows 11 PC ↔ Any Android Tablet",
        },
        ipados_guest: {
          title: "iPadOS Guest",
          subtitle: "Mac / PC ↔ iPad without same-Apple-ID lock-in",
        },
      },
      emailPlaceholder: "Optional email for launch alert",
      submitButton: "Submit Vote",
      submittingButton: "Saving…",
      successMessage: "Vote counted — thank you for shaping the roadmap.",
    },
  },
  faq: {
    eyebrow: "FAQ",
    title: "Simple answers before you buy.",
    subtitle: "Compatibility, Huawei tablets, payment options, and how your license key works.",
    items: [
      {
        question: "How is duetoo different from Apple Sidecar or Duet Display?",
        answer:
          `Apple Sidecar only works with iPads logged into the exact same Apple ID. Other cross-platform apps often charge yearly subscriptions or require cloud logins. duetoo is buy-once, own-forever — starting at $${pricing.standardPrice} Standard ($${pricing.founderPrice} Pro Founder for the first 100 buyers).`,
      },
      {
        question: "Does it work on Huawei MatePad tablets without Google Play Services?",
        answer:
          "Yes — Huawei MatePad (HarmonyOS and non-GMS tablets) is tested directly. duetoo uses zero Google Play Services and offers a direct standalone APK alongside Google Play.",
      },
      {
        question: "Should I use Wi-Fi or a USB-C cable?",
        answer:
          "Both work out of the box. 5 GHz Wi-Fi lets you work wireless across your desk, while plugging in any USB-C cable gives you instant 60fps zero-lag performance even on crowded Wi-Fi networks.",
      },
      {
        question: "How does the license key work? Do I need internet every day?",
        answer:
          "The Android app is completely free to install on all your tablets. You enter your personal license key once on your Mac (up to 2 personal Macs, replaceable anytime). After that one-second activation, duetoo works 100% offline over your local network or USB cable.",
      },
      {
        question: "How can I pay from Egypt, Saudi Arabia, the Gulf, or abroad?",
        answer:
          "We support international & Gulf cards / Apple Pay (including Saudi STC Pay Visa cards), PayPal, and instant local peer-to-peer transfers like InstaPay in Egypt — with zero forced account registration.",
      },
      {
        question: "What if duetoo doesn’t work properly on my tablet?",
        answer:
          "You are covered by a 14-day refund guarantee. If your Mac or Android tablet runs into any compatibility issue we can’t solve quickly, message us within 14 days for a full refund.",
      },
    ],
  },
  betaPage: {
    backHome: "Back to duetoo home",
    eyebrow: "60-Day Free Open Beta & Setup Guide",
    title: "Set up duetoo in 3 minutes.",
    subtitle:
      "Install the macOS host app (v1.0.0) and the free Android receiver on Huawei MatePad, Samsung Galaxy Tab, Xiaomi Pad, or Lenovo Tab.",
    channelsTitle: "1. Download for Your Devices",
    channels: {
      macDmg: {
        title: "macOS Host App (DMG)",
        badge: `macOS ${versions.macos.minVersion}+ · Apple Silicon & Intel`,
        description:
          "Menu-bar Mac app with extended HiDPI screen, Reverse Cast window, and local File Drop.",
        ctaReady: "Download macOS DMG",
        ctaPending: "Request DMG via Beta Form Below",
      },
      huaweiApk: {
        title: "Direct Android APK (Huawei Ready)",
        badge: `Android ${versions.android.minVersion}+ · No Google Services Needed`,
        description:
          "Free standalone APK verified on Huawei MatePad (HarmonyOS) and any Android 8.0+ tablet.",
        ctaReady: "Download Direct APK",
        ctaPending: "Request Direct APK Below",
      },
      googlePlay: {
        title: "Google Play Closed Testing",
        badge: "60-Day Open Beta Track",
        description:
          "Join with your Google Play email for automatic updates on Samsung, Xiaomi, and Lenovo tablets.",
        ctaReady: "Join Google Play Beta",
        ctaPending: "Apply for Play Beta Below",
      },
    },
    stepsTitle: "2. Connect in 3 Simple Steps",
    steps: [
      {
        title: "Open Duetoo on your Mac",
        body: "Drag Duetoo.app into /Applications. On pre-notarized beta builds, right-click Duetoo.app → Open once, then allow Screen Recording & Accessibility.",
      },
      {
        title: "Open Duetoo on your Android tablet",
        body: "Install from Google Play or the direct APK. Keep both devices on the same Wi-Fi network, or plug in a USB-C cable.",
      },
      {
        title: "Scan QR once & start working",
        body: "Scan the QR code from the Mac menu bar (or enter the 6-digit code) — and drag your first Mac window straight onto your tablet.",
      },
    ],
    joinCardTitle: `Join the Closed Beta & Lock In the $${pricing.founderPrice} Pro Founder Price`,
    joinCardSubtitle:
      `Enter your email and tablet brand — we’ll send your download links and reserve your $${pricing.founderPrice} Pro founder license.`,
  },
  guidesPage: {
    backHome: "Back to home",
    eyebrow: "Setup & Comparison Guides",
    title: "Simple guides for Mac + Android tablet owners.",
    subtitle:
      "Clear walkthroughs for getting 60fps extended display performance on your desk.",
    upcomingBadge: "Publishing Soon",
    plannedTopics: [
      {
        slug: "huawei-matepad-second-screen-for-macbook",
        title: "How to Use Huawei MatePad (HarmonyOS) as a Second Screen for MacBook",
        summary:
          "Step-by-step Wi-Fi and USB-C setup for non-GMS MatePad tablets without cloud accounts.",
      },
      {
        slug: "samsung-galaxy-tab-macos-extended-display",
        title: "Samsung Galaxy Tab S / FE as a 60fps Extended Display on macOS",
        summary:
          "HiDPI scaling, USB-C zero-lag mode, and Reverse Cast workflow.",
      },
      {
        slug: "apple-sidecar-alternatives-for-android-tablets",
        title: "Apple Sidecar vs Duet Display vs duetoo: Honest Comparison",
        summary:
          "When free Sidecar is enough, and what to pick when your tablet runs Android.",
      },
    ],
  },
  footer: {
    tagline: "One desk, two surfaces — native macOS ↔ Android screen, control, and file drop.",
    guidesLabel: "Guides",
    betaLabel: "60-Day Free Beta",
    supportEmailLabel: "Email Support",
    whatsappLabel: "WhatsApp",
    copyright: `© ${new Date().getFullYear()} duetoo. All rights reserved.`,
    localPrivacyNote: "100% local encrypted link · Zero cloud accounts.",
  },
};
