import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "./types";

const { versions, pricing, demoDeviceName } = siteConfig;
const saveAmount = pricing.proPrice - pricing.founderPrice;

export const enDictionary: SiteDictionary = {
  locale: "en",
  seo: {
    title: "duetoo — One desk. Two screens. (Mac & Android Tablet)",
    description:
      "Extend or mirror your Mac screen to an Android tablet like Huawei MatePad 11 over local Wi-Fi or USB-C. Reverse Cast and File Drop with no cloud accounts.",
  },
  nav: {
    features: "Features",
    screens: "Screens",
    compare: "Compare",
    pricing: "Pricing",
    beta: "Beta",
    cta: "Join the beta",
    switchLangLabel: "العربية",
    switchLangHref: "/ar",
  },
  hero: {
    badge: "Closed beta · Applications open",
    headline: "Your Android tablet is a real second screen for Mac",
    headlineAccentParts: ["Android tablet", "Mac"],
    subheadline:
      "Extend or mirror your Mac to the Android tablet you already own over local Wi-Fi or USB-C. Drag files both ways — no cloud accounts or forced subscriptions.",
    primaryCta: "Join the beta",
    secondaryCta: "Watch the video (37s)",
    trustChecks: [
      "Works without Google services",
      "14-day returns",
      `Founders price $${pricing.founderPrice}`,
    ],
    nearbyPill: "Android Tablet Nearby",
    startLabel: "Start",
    videoToggleFilm: "Overview video (37s)",
    videoToggleTour: "App screenshots",
    soundOn: "Mute",
    soundOff: "Play with sound",
    quickSteps: [
      {
        step: "01",
        title: "Open duetoo on Mac & Android",
        detail: "Menu-bar host on macOS and companion receiver on your tablet.",
      },
      {
        step: "02",
        title: "Pair over Wi-Fi or USB-C",
        detail: "Scan a local QR code on Wi-Fi, or plug in USB-C for the lowest latency.",
      },
      {
        step: "03",
        title: "Work across both screens",
        detail: "Extend or mirror your Mac desktop, control your tablet, and send files locally.",
      },
    ],
  },
  gallery: {
    eyebrow: "Inside duetoo",
    title: "Actual macOS Control Center captures",
    subtitle: `Direct screenshots from duetoo v${versions.appVersion} paired with ${demoDeviceName}.`,
    recordingTodoLabel: "",
    items: [
      {
        id: "devices",
        label: "Devices",
        caption: `Connected ${demoDeviceName} card showing link type, quick actions, and paired device list.`,
        alt: `duetoo macOS Control Center Devices tab showing ${demoDeviceName} connected over Wi-Fi`,
      },
      {
        id: "displays",
        label: "Displays",
        caption: "Display arrangement canvas with Extend / Mirror switching and encoding controls.",
        alt: "duetoo macOS Control Center Displays tab showing built-in display and external display arrangement",
      },
      {
        id: "filedrop",
        label: "File Drop",
        caption: `Direct file transfer queue sending an image to ${demoDeviceName} over the local connection.`,
        alt: `duetoo macOS Control Center File Drop tab transferring an image to ${demoDeviceName}`,
      },
    ],
  },
  features: {
    eyebrow: "Core Features",
    title: "Built for Mac + Android desks",
    subtitle: "Benefit-led workflows that run locally over your network or USB-C cable.",
    tabletChipsTitle: "Supported tablet families",
    items: [
      {
        id: "extend",
        tag: "Wi-Fi & USB-C",
        title: "Extend or mirror your Mac display",
        description:
          "Use Huawei MatePad, Samsung Galaxy Tab, Xiaomi Pad, or Lenovo Tab as a secondary macOS monitor. Plug in USB-C for the lowest latency.",
        alt: "Illustration of a Mac and Android tablet linked as an extended display",
      },
      {
        id: "reverse",
        tag: "Pro",
        title: "Reverse Cast — Android on Mac",
        description:
          "View and control your Android tablet inside a floating window on macOS using your Mac keyboard and trackpad.",
        alt: "Illustration of an Android tablet screen floating above a Mac desk",
      },
      {
        id: "filedrop",
        tag: "Local transfer",
        title: "File Drop (Mac ⇄ Android)",
        description:
          "Send photos, PDFs, and documents between Mac and Android over your encrypted local connection. Files save to Downloads/duetoo.",
        alt: "Stylized PDF, JPG, and DOCX icons representing local file transfer",
      },
      {
        id: "license",
        tag: "No cloud lock-in",
        title: "Offline after activation",
        description:
          "Pair with a local QR code or 6-digit PIN. Your license activates once on macOS and works offline on up to 2 personal Macs.",
        alt: "Six-digit local pairing code boxes",
      },
    ],
    betaStripTitle: "In active testing",
    betaStripItems: [
      {
        name: "Shared Keyboard & Mouse",
        badge: "In testing",
        description:
          "Move your Mac cursor across the edge onto your tablet. Still being stabilized for production.",
      },
      {
        name: "Shared Clipboard",
        badge: "In testing",
        description:
          "Copy text between Mac and Android devices. Marked while edge cases are resolved.",
      },
    ],
  },
  comparison: {
    eyebrow: "Comparison",
    title: "How duetoo fits in",
    subtitle: "A straightforward breakdown for desks pairing a MacBook with an Android tablet.",
    swipeHint: "Swipe horizontally to compare all columns",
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
        sidecar: { status: "yes", text: "Built into macOS" },
        phoneLink: { status: "no", text: "Windows PC only" },
        ecosystems: { status: "no", text: "Windows laptops only" },
        duetoo: { status: "yes", text: `macOS ${versions.macos.minVersion}+` },
      },
      {
        feature: "Works with Android tablets",
        sidecar: { status: "no", text: "iPad only" },
        phoneLink: { status: "partial", text: "Select devices only" },
        ecosystems: { status: "no", text: "Locked to matching brand laptop" },
        duetoo: { status: "yes", text: "Android 8.0+ & HarmonyOS" },
      },
      {
        feature: "Extend display",
        sidecar: { status: "yes", text: "iPad only" },
        phoneLink: { status: "no", text: "App mirroring only" },
        ecosystems: { status: "partial", text: "Locked to brand laptop" },
        duetoo: { status: "yes", text: "Wi-Fi & low-latency USB-C" },
      },
      {
        feature: "Reverse Cast (Android → Mac)",
        sidecar: { status: "no", text: "Not supported" },
        phoneLink: { status: "partial", text: "Windows only" },
        ecosystems: { status: "partial", text: "Brand laptop only" },
        duetoo: { status: "yes", text: "Floating macOS window (Pro)" },
      },
      {
        feature: "File Drop",
        sidecar: { status: "partial", text: "AirDrop (Apple devices only)" },
        phoneLink: { status: "partial", text: "Windows only" },
        ecosystems: { status: "partial", text: "Same brand only" },
        duetoo: { status: "yes", text: "Direct local Mac ⇄ Android" },
      },
      {
        feature: "No single-account lock-in",
        sidecar: { status: "no", text: "Requires same Apple ID" },
        phoneLink: { status: "no", text: "Requires Microsoft login" },
        ecosystems: { status: "no", text: "Requires vendor cloud login" },
        duetoo: { status: "yes", text: "Local pairing · No account" },
      },
      {
        feature: "Pricing model",
        sidecar: { status: "partial", text: "Included with iPad" },
        phoneLink: { status: "partial", text: "Requires Windows" },
        ecosystems: { status: "no", text: "Requires matching brand PC" },
        duetoo: {
          status: "yes",
          text: `One-time from $${pricing.standardPrice}`,
        },
      },
    ],
    candidNote:
      "Already using a recent Mac and iPad on the same Apple Account? Apple Sidecar works well. duetoo is built for Mac + Android tablet setups.",
  },
  pricing: {
    eyebrow: "Pricing",
    title: "Pay once. Keep this version.",
    subtitle:
      "No forced subscriptions. Year-one updates included — renewing later is optional.",
    scarcityZeroSold: `Founder offer limited to the first ${pricing.founderCap} licenses`,
    scarcityWithSold: `${pricing.soldCount} of ${pricing.founderCap} founder licenses claimed · ${pricing.remainingCount} remaining`,
    paymentMethods: ["Cards", "Apple Pay", "STC Pay", "InstaPay", "PayPal"],
    betaTier: {
      id: "beta",
      name: "Beta",
      badge: "By invite",
      tagline: "14-day closed beta for invited Mac + Android testers.",
      priceLabel: "Invite",
      priceNote: "14 days · no public download",
      features: [
        "macOS host + Android companion",
        "Wi-Fi & USB-C pairing",
        "Direct APK for non-GMS tablets",
      ],
      cta: "Join the beta",
    },
    tiers: [
      {
        id: "standard",
        name: "Standard",
        tagline: "Daily second-screen setup over Wi-Fi and USB-C.",
        priceUsd: pricing.standardPrice,
        priceNote: "one-time · keep this version forever",
        renewalNote: `Updates for 1 year included · optional $${pricing.standardRenewalPrice}/yr after`,
        features: [
          "Extend & Mirror macOS (Wi-Fi + USB-C)",
          "File Drop (Mac ⇄ Android)",
          "Shared Clipboard (in testing)",
          "2 Macs + multiple personal Android tablets",
          "Huawei MatePad support (no Google Play Services)",
        ],
        cta: `Reserve Standard — $${pricing.standardPrice}`,
      },
      {
        id: "pro",
        name: "Pro",
        badge: `Founder · first ${pricing.founderCap}`,
        saveBadge: `Save $${saveAmount}`,
        tagline: "Two-way control and multi-tablet support.",
        priceUsd: pricing.founderPrice,
        regularPriceUsd: pricing.proPrice,
        priceNote: `founder price (regular $${pricing.proPrice})`,
        renewalNote: `Updates included until Windows Host launches · optional $${pricing.proRenewalPrice}/yr after`,
        features: [
          "Everything in Standard",
          "Reverse Cast with mouse & keyboard control",
          "Shared Keyboard & Mouse (in testing)",
          "Android Webcam & Mic for macOS",
          "Multi-tablet simultaneous displays",
        ],
        comingLaterLabel: "Coming later",
        comingLater: ["Windows Host access when Phase 2 launches"],
        cta: `Reserve Pro Founder — $${pricing.founderPrice}`,
      },
    ],
    modelNote:
      "When your update window ends, your installed version keeps working offline. Renewing updates is optional.",
    refundHeadline: `${pricing.refundWindowDays}-day compatibility refund`,
    refundBody:
      "If duetoo doesn't run properly on your Mac and Android tablet within 14 days of purchase, contact support with your receipt for a refund.",
    specsTitle: "Requirements",
    specs: {
      macosLabel: "The Mac",
      macosValue: `macOS ${versions.macos.minVersion.replace(/\.0$/, "")} or later · Apple Silicon & Intel`,
      androidLabel: "The tablet",
      androidValue: `Android ${versions.android.minVersion} or later · No Google Play Services required`,
      versionLabel: "Build",
      versionValue: `duetoo v${versions.appVersion} · closed beta`,
      licenseLabel: "License",
      signingLabel: "macOS signing",
      signingNotarized: "Signed & notarized by Apple",
      signingUnsignedBadge: "Early access build (pre-notarization)",
      signingUnsignedToggle: "How first launch works with Gatekeeper",
      signingUnsignedExplanation:
        "Apple Developer notarization is still pending for general release. During the closed beta, right-click Duetoo.app and click Open once, then allow Screen Recording & Accessibility in System Settings.",
      tabletsTitle: "Tablet families",
    },
  },
  checkout: {
    closeLabel: "Close reservation drawer",
    plans: {
      standard: {
        planId: "standard",
        planName: "Standard",
        priceUsd: pricing.standardPrice,
        offerSummary: `Standard · $${pricing.standardPrice} one-time`,
        title: `Reserve Standard — $${pricing.standardPrice}`,
        subtitle:
          "Buy once and keep this version forever with 1 year of updates included. Leave your email and tablet model to be notified when checkout opens.",
        submitLabel: `Reserve Standard — $${pricing.standardPrice}`,
        whatsappPrefill: `Hi duetoo! I'd like to reserve the Standard plan ($${pricing.standardPrice} one-time).`,
      },
      pro: {
        planId: "pro",
        planName: "Pro Founder",
        priceUsd: pricing.founderPrice,
        regularPriceUsd: pricing.proPrice,
        offerSummary: `Pro Founder · $${pricing.founderPrice} one-time (regular $${pricing.proPrice})`,
        title: `Reserve Pro Founder — $${pricing.founderPrice}`,
        subtitle: `Lock in Pro for $${pricing.founderPrice} (regular $${pricing.proPrice}) with updates included until Windows Host launches. Leave your email and tablet model — no account needed.`,
        submitLabel: `Reserve Pro Founder — $${pricing.founderPrice}`,
        whatsappPrefill: `Hi duetoo! I'd like to reserve the Pro Founder plan ($${pricing.founderPrice} one-time).`,
      },
    },
    waitlist: {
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
      submittingButton: "Reserving…",
      successTitle: "Spot reserved.",
      successBody:
        "We saved your email, selected plan, and tablet model. Want to test early? Join the closed beta list on the Beta page.",
      errorGeneric: "Please enter a valid email address and try again.",
    },
    manual: {
      subtitle: "No account required. Choose a payment option below:",
      methodsLabel: "1. Choose payment method",
      cardCta: "Pay by Card / Apple Pay (incl. STC Pay card)",
      cardSubnote: "Visa, Mastercard, Apple Pay, and STC Pay cards.",
      instapayTitle: "InstaPay (Egypt)",
      instapayCopy: "Copy InstaPay",
      instapayCopied: "Copied",
      instapayOpenApp: "Open InstaPay link",
      paypalCta: "Pay via PayPal",
      directTransferNote:
        "Prefer another local transfer method? Message us on WhatsApp for transfer details.",
      step2Title: "2. Send payment screenshot on WhatsApp",
      step2Body: "Attach your transfer confirmation in the pre-filled WhatsApp message.",
      step2WhatsappCta: "Send receipt on WhatsApp",
      step2EmailFallback: "Send receipt via email",
      step3Title: "3. Receive your personal license key",
      step3Body:
        "We send your activation key (up to 2 Macs) and closed beta installation instructions.",
      noAccountNote: "No card data stored on this site · 14-day refund guarantee.",
    },
    mor: {
      subtitle:
        "Pay with Card or Apple Pay. Your license key and setup instructions are sent automatically after checkout.",
      ctaPrefix: "Continue to checkout",
      instantDeliveryNote: "Automated email delivery · No duetoo account needed.",
      refundReminder: `Backed by our ${pricing.refundWindowDays}-day refund guarantee.`,
    },
  },
  makerAndProof: {
    makerEyebrow: "About the Maker",
    makerTitle: "Built by an independent developer",
    makerBody: "",
    makerNamePlaceholder: "",
    makerRolePlaceholder: "",
    proofEyebrow: "Beta Feedback",
    proofTitle: "Quotes from real beta testers",
    proofPlaceholder: "",
  },
  betaAndVote: {
    closing: {
      eyebrow: "Closed beta",
      title: "Own a Mac + Android tablet? Join the beta.",
      description:
        "There is no public download yet. Request access to the 14-day closed beta for macOS and Android (Google Play Closed Testing or direct APK for Huawei MatePad).",
      perks: [
        "Invites are sent in small test waves",
        "Tested on macOS 14+ and Android 8.0+",
        `Active testers can lock in the $${pricing.founderPrice} Pro Founder price`,
      ],
      cta: "Join the beta",
    },
    vote: {
      eyebrow: "Roadmap vote",
      title: "Which platform should come next?",
      subtitle: "macOS + Android comes first. Vote for what to prioritize next.",
      options: {
        windows_host: {
          title: "Windows Host",
          subtitle: "Windows 11 PC + Android tablet",
        },
        ipados_guest: {
          title: "iPadOS Guest",
          subtitle: "Mac / PC + iPad without same Apple ID",
        },
      },
      emailPlaceholder: "Optional email for launch alert",
      submitButton: "Submit vote",
      submittingButton: "Saving…",
      successMessage: "Vote recorded — thank you.",
    },
  },
  faq: {
    eyebrow: "FAQ",
    title: "Common questions",
    subtitle: "Compatibility, Huawei support, licensing, and beta availability.",
    items: [
      {
        question: "Can I download duetoo right now?",
        answer:
          "Not publicly yet. duetoo is in a 14-day closed beta. Submit your email and tablet model on the Beta page and we'll invite you in the next test batch.",
      },
      {
        question: "Does it work on Huawei MatePad without Google Play Services?",
        answer: `Yes. ${demoDeviceName} is a primary test device. The Android companion does not depend on Google Play Services and is distributed as a direct APK for HarmonyOS / non-GMS tablets.`,
      },
      {
        question: "Should I use Wi-Fi or a USB-C cable?",
        answer:
          "Both are supported. Local Wi-Fi gives you cable-free convenience, and plugging in a USB-C cable gives you the lowest latency on crowded networks.",
      },
      {
        question: "How do the Standard and Pro licenses work?",
        answer: `Buy once and keep the version you purchased forever. Year 1 of updates is included; optional renewals are $${pricing.standardRenewalPrice}/yr for Standard and $${pricing.proRenewalPrice}/yr for Pro. Founder Pro ($${pricing.founderPrice}) includes updates until Windows Host launches.`,
      },
      {
        question: "Are Shared Keyboard & Mouse and Shared Clipboard stable?",
        answer:
          "Both are currently in testing while edge cases across Android vendors are stabilized. Extend/Mirror, Reverse Cast, and File Drop are the primary focus.",
      },
      {
        question: "What if it doesn't work well on my tablet?",
        answer: `Purchases include a ${pricing.refundWindowDays}-day compatibility refund guarantee. Contact support with your receipt within 14 days if an issue can't be resolved.`,
      },
    ],
  },
  betaPage: {
    seoTitle: "Join the Closed Beta & Setup Guide · duetoo",
    seoDescription:
      "Request an invite to the duetoo 14-day closed beta for macOS and Android tablets (Huawei MatePad, Galaxy Tab, Xiaomi Pad, Lenovo Tab).",
    backHome: "Back to duetoo home",
    eyebrow: "Closed Beta",
    title: "Join the duetoo 14-day beta",
    subtitle: `There is no public download yet. Request an invite for macOS ${versions.macos.minVersion}+ and Android ${versions.android.minVersion}+ (${demoDeviceName} and other Android tablets).`,
    availabilityNotice:
      "Closed beta notice: Builds are shared only with invited testers via email. No public download links are active.",
    channelsTitle: "Distribution tracks (by invite)",
    channels: {
      macDmg: {
        title: "macOS Host App",
        badge: `macOS ${versions.macos.minVersion}+ · Apple Silicon & Intel`,
        description:
          "Menu-bar host app with Extend/Mirror display, Reverse Cast viewer, and local File Drop.",
        ctaReady: "Join the beta",
        ctaPending: "Join the beta",
      },
      huaweiApk: {
        title: "Direct Android APK (Huawei Ready)",
        badge: `Android ${versions.android.minVersion}+ · No Google Services`,
        description: `Standalone APK tested on ${demoDeviceName} (HarmonyOS / non-GMS) and Android 8.0+ tablets.`,
        ctaReady: "Join the beta",
        ctaPending: "Join the beta",
      },
      googlePlay: {
        title: "Google Play Closed Testing",
        badge: "14-Day Play Store Track",
        description:
          "Invite-only track using your Google Play email for automatic beta updates.",
        ctaReady: "Join the beta",
        ctaPending: "Join the beta",
      },
    },
    stepsTitle: "How setup works once invited",
    steps: [
      {
        title: "Install on macOS 14+",
        body: "Move Duetoo.app to /Applications. On pre-notarized beta builds, right-click Duetoo.app and click Open once, then allow Screen Recording & Accessibility.",
      },
      {
        title: "Install the Android companion",
        body: `Install from your invite (Google Play Closed Testing or direct APK on ${demoDeviceName}). Connect both devices to the same Wi-Fi network or plug in a USB-C cable.`,
      },
      {
        title: "Pair once with QR or PIN",
        body: "Scan the QR code from the Mac menu bar (or enter the 6-digit code) to link both devices locally.",
      },
    ],
    joinCardTitle: "Request a beta invite",
    joinCardSubtitle: `Enter your email and tablet model — we'll notify you when the next batch opens and reserve the $${pricing.founderPrice} Pro Founder option.`,
    joinSubmitLabel: "Join the beta",
  },
  guidesPage: {
    seoTitle: "Setup Guides · duetoo",
    seoDescription:
      "Concise setup guides for installing duetoo and pairing your Mac with an Android tablet over USB-C or local Wi-Fi.",
    backHome: "Back to home",
    eyebrow: "Guides",
    title: "Setup guides",
    subtitle: "Short, practical walkthroughs for installing and pairing duetoo.",
    guides: [
      {
        slug: "install-duetoo",
        badge: "Guide 01",
        title: "Install duetoo on macOS & Android",
        summary: "Prerequisites, macOS permissions, and non-GMS Huawei MatePad installation.",
        steps: [
          `macOS host: Requires macOS ${versions.macos.minVersion}+ (Apple Silicon or Intel). Move Duetoo.app to /Applications.`,
          "Grant Screen Recording and Accessibility permissions in System Settings → Privacy & Security, then restart duetoo.",
          `Android companion: Requires Android ${versions.android.minVersion}+. Direct APK works on ${demoDeviceName} without Google Play Services.`,
        ],
      },
      {
        slug: "pair-over-usb-c",
        badge: "Guide 02",
        title: "Pair over USB-C for the lowest latency",
        summary: "Connect your Mac and Android tablet directly with a USB-C cable.",
        steps: [
          "Enable Developer Options and USB Debugging on your Android tablet.",
          "Plug in a USB-C data cable between your Mac and tablet, then tap Allow on the USB debugging prompt.",
          "Open duetoo on both devices and select the USB cable connection option to establish the local tunnel.",
        ],
      },
      {
        slug: "pair-over-wifi",
        badge: "Guide 03",
        title: "Pair over local Wi-Fi",
        summary: "Connect wirelessly on the same 5 GHz Wi-Fi network using QR or 6-digit PIN.",
        steps: [
          "Keep both your Mac and Android tablet connected to the same local Wi-Fi network (5 GHz recommended).",
          "Open duetoo on your Mac and open the pairing window to display the QR code and 6-digit PIN.",
          "Scan the QR code from the Android app (or enter the PIN) to trust the device locally.",
        ],
      },
    ],
    betaCta: "Join the beta to test these steps",
  },
  privacyPage: {
    seoTitle: "Privacy Policy (Draft) · duetoo",
    seoDescription: "Draft privacy policy for the duetoo website and local desktop/tablet app.",
    backHome: "Back to home",
    draftNotice:
      "Draft — legal entity, jurisdiction, and contact email will be finalized before public launch.",
    title: "Privacy Policy",
    lastUpdated: "Draft · Last updated December 2026",
    sections: [
      {
        heading: "1. Who we are",
        body: "Operator details (legal entity or individual, mailing address/country, and privacy contact email) will be published before general availability.",
      },
      {
        heading: "2. Local-first screen & file data",
        body: "duetoo streams display video, input events, and transferred files directly between your paired Mac and Android device over your local Wi-Fi network or USB-C cable. Screen content and transferred files are not routed through duetoo servers.",
      },
      {
        heading: "3. Website forms (Beta, Waitlist, Roadmap Vote)",
        body: "When you submit your email and tablet model on this site, we store that information solely to send closed beta invites, launch notifications, or respond to your roadmap vote. Storage provider and retention details will be specified before public launch.",
      },
      {
        heading: "4. Contact & deletion requests",
        body: "A support email for export or deletion requests will be published when available. Until then, use the contact channels listed on the site when configured.",
      },
    ],
  },
  termsPage: {
    seoTitle: "Terms of Service (Draft) · duetoo",
    seoDescription: "Draft terms of service for the duetoo closed beta and software licenses.",
    backHome: "Back to home",
    draftNotice:
      "Draft — legal entity, governing law, and contact email will be finalized before public launch.",
    title: "Terms of Service",
    lastUpdated: "Draft · Last updated December 2026",
    sections: [
      {
        heading: "1. Operator & acceptance",
        body: "By joining the beta or purchasing a license, you agree to these draft terms. Operator name and governing jurisdiction will be published before general availability.",
      },
      {
        heading: "2. Closed beta software",
        body: "duetoo is currently offered in a closed beta. Features labeled as in testing (such as Shared Keyboard & Mouse and Shared Clipboard) may change or have known limitations while under active development.",
      },
      {
        heading: "3. License terms (buy once + optional updates)",
        body: "Paid licenses grant a non-exclusive personal license to activate the desktop host on up to 2 personal Macs and pair with multiple personal Android tablets. You may keep using the version released within your update window indefinitely; renewing updates after year 1 is optional.",
      },
      {
        heading: "4. Refunds & contact",
        body: `Eligible purchases include a ${pricing.refundWindowDays}-day compatibility refund window. Final billing processor details and official support email will be published before public launch.`,
      },
    ],
  },
  footer: {
    tagline: "One desk. Two screens. Local Mac & Android display bridge.",
    guidesLabel: "Guides",
    betaLabel: "Join the beta",
    privacyLabel: "Privacy",
    termsLabel: "Terms",
    supportEmailLabel: "Support",
    supportTodoLabel: "Support",
    whatsappLabel: "WhatsApp",
    copyright: `© ${new Date().getFullYear()} duetoo.`,
    localPrivacyNote: "Local encrypted pairing · No cloud accounts.",
  },
};
