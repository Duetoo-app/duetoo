import {
  buildWhatsAppUrl,
  cleanEnvString,
  cleanPhoneDigits,
  parseBoundedInt,
} from "@/lib/utils";

export type CheckoutMode = "waitlist" | "manual" | "mor";
export type SigningStatus = "unsigned_beta" | "notarized";

const rawCheckoutMode = cleanEnvString(process.env.NEXT_PUBLIC_CHECKOUT_MODE);
const configuredCheckoutMode: CheckoutMode =
  rawCheckoutMode === "manual" || rawCheckoutMode === "mor" || rawCheckoutMode === "waitlist"
    ? rawCheckoutMode
    : "waitlist";

const rawSigningStatus = cleanEnvString(process.env.NEXT_PUBLIC_SIGNING_STATUS);
const signingStatus: SigningStatus =
  rawSigningStatus === "notarized" ? "notarized" : "unsigned_beta";

const checkoutUrl = cleanEnvString(process.env.NEXT_PUBLIC_CHECKOUT_URL);
const instapayAddress = cleanEnvString(process.env.NEXT_PUBLIC_INSTAPAY_ADDRESS);
const instapayUrl = cleanEnvString(process.env.NEXT_PUBLIC_INSTAPAY_URL);
const paypalUrl = cleanEnvString(process.env.NEXT_PUBLIC_PAYPAL_URL);
const founderPriceEgp = cleanEnvString(process.env.NEXT_PUBLIC_FOUNDER_PRICE_EGP);
const whatsappDigits = cleanPhoneDigits(process.env.NEXT_PUBLIC_WHATSAPP_NUMBER);
const supportEmail = cleanEnvString(process.env.NEXT_PUBLIC_SUPPORT_EMAIL);

const hasAnyManualChannel = Boolean(
  checkoutUrl || instapayAddress || instapayUrl || paypalUrl || whatsappDigits
);

/**
 * Safe checkout mode resolution:
 * - `mor` requires `checkoutUrl`
 * - `manual` works as soon as ANY personal payment channel (Card link, InstaPay, PayPal, or WhatsApp) is set
 * Otherwise falls back cleanly to `waitlist` so users never hit a dead button.
 */
const effectiveCheckoutMode: CheckoutMode =
  configuredCheckoutMode === "mor" && !checkoutUrl
    ? "waitlist"
    : configuredCheckoutMode === "manual" && !hasAnyManualChannel
      ? "waitlist"
      : configuredCheckoutMode;

const founderCap = 1000;
const soldCount = parseBoundedInt(
  process.env.NEXT_PUBLIC_FOUNDER_SOLD_COUNT,
  0,
  0,
  founderCap
);

export const siteConfig = {
  name: "duetoo",
  displayName: "Duetoo",
  siteUrl:
    cleanEnvString(process.env.NEXT_PUBLIC_SITE_URL) ||
    "https://duetoo-landing.vercel.app",

  checkoutMode: effectiveCheckoutMode,
  configuredCheckoutMode,
  signingStatus,

  /**
   * Actual deployment targets and versions read directly from:
   * - macos/Package.swift (.macOS(.v14)) & macos/Info.plist (LSMinimumSystemVersion = 14.0, CFBundleShortVersionString = 1.0.0)
   * - android/app/build.gradle (minSdk 26, targetSdk 34, versionName "1.0.0")
   */
  versions: {
    appVersion: "1.0.0",
    buildNumber: 1,
    bundleId: "com.dutoo.dutoo",
    macos: {
      minVersion: "14.0",
      codename: "Sonoma",
      architectures: ["arm64", "x86_64"] as const,
    },
    android: {
      minSdk: 26,
      targetSdk: 34,
      minVersion: "8.0",
      codename: "Oreo",
      requiresPlayServices: false,
    },
  },

  pricing: {
    currency: "USD",
    currencySymbol: "$",
    betaFreeDays: 60,
    betaUserCap: 1000,
    annualMonthlyPrice: 2,
    annualBilledPrice: 24,
    monthlyPrice: 2.99,
    founderPrice: 19,
    founderPriceEgp,
    regularPrice: 59,
    standardPrice: 2,
    standardRenewalPrice: 24,
    proPrice: 59,
    proRenewalPrice: 25,
    founderCap,
    soldCount,
    remainingCount: Math.max(0, founderCap - soldCount),
    refundWindowDays: 14,
    macsPerLicense: 2,
    devicesPerLicense: {
      en: "2 Macs + unlimited personal Android tablets",
      ar: "جهازين ماك + عدد غير محدود من أجهزة التابلت الشخصية",
    },
    tiers: [
      {
        id: "standard",
        priceUsd: 2,
        renewalUsdPerYear: 24,
        featured: false,
      },
      {
        id: "pro",
        priceUsd: 59,
        founderPriceUsd: 19,
        renewalUsdPerYear: 25,
        featured: true,
      },
    ] as const,
  },

  media: {
    heroReelUrl:
      cleanEnvString(process.env.NEXT_PUBLIC_DEMO_VIDEO_URL) ||
      "/brand/media/final-vid-web.mp4",
    heroPosterUrl: "/brand/media/final-vid-poster.jpg",
    extendClipUrl: "/brand/media/hero-real-ui.mp4",
    reverseDropClipUrl: "/brand/media/reverse-drop-clip.mp4",
    studioExtendImg: "/brand/media/studio-extend.jpg",
    studioReverseImg: "/brand/media/studio-reverse.jpg",
    studioFileDropImg: "/brand/media/studio-filedrop.jpg",
    studioUsbImg: "/brand/media/studio-usb.jpg",
    shotDisplays: "/brand/screenshots/mac-displays.png",
    shotDevices: "/brand/screenshots/mac-devices.png",
    shotReverseCast: "/brand/screenshots/mac-reverse-cast.png",
    shotFileDrop: "/brand/screenshots/mac-filedrop.png",
    shotTabletExtended: "/brand/screenshots/tablet-extended.png",
    shotTabletThumb: "/brand/screenshots/tablet-reverse-thumbnail.png",
  },

  tabletMatrix: [
    {
      id: "huawei",
      brandEn: "Huawei MatePad",
      brandAr: "Huawei MatePad",
      noteEn: "Direct APK · Works without Google Play Services (HarmonyOS & Android)",
      noteAr: "ملف APK مباشر · يعمل بدون خدمات قوقل (HarmonyOS وأندرويد)",
      highlightDirectApk: true,
    },
    {
      id: "samsung",
      brandEn: "Samsung Galaxy Tab",
      brandAr: "Samsung Galaxy Tab",
      noteEn: "S / FE / A series · Wi-Fi & USB low-latency streaming",
      noteAr: "فئات S و FE و A · اتصال محلي عبر Wi-Fi أو سلك USB",
      highlightDirectApk: false,
    },
    {
      id: "xiaomi",
      brandEn: "Xiaomi / Redmi Pad",
      brandAr: "Xiaomi / Redmi Pad",
      noteEn: "HyperOS & MIUI Pad · Full 60fps virtual display",
      noteAr: "أنظمة HyperOS و MIUI · شاشة ممتدة حقيقية بسلاسة عالية",
      highlightDirectApk: false,
    },
    {
      id: "lenovo",
      brandEn: "Lenovo Tab",
      brandAr: "Lenovo Tab",
      noteEn: "Tab P / M / Legion · Standard Android 8.0+ (API 26+)",
      noteAr: "فئات P و M و Legion · أندرويد 8.0 فأحدث",
      highlightDirectApk: false,
    },
  ] as const,

  links: {
    checkoutUrl,
    instapayAddress,
    instapayUrl,
    paypalUrl,
    whatsappDigits,
    whatsappUrl: buildWhatsAppUrl(whatsappDigits),
    supportEmail,
    macDmgUrl:
      cleanEnvString(process.env.NEXT_PUBLIC_MAC_DMG_URL) ||
      "https://github.com/Duetoo-app/duetoo/releases/latest/download/Duetoo.dmg",
    androidApkUrl: cleanEnvString(process.env.NEXT_PUBLIC_ANDROID_APK_URL),
    playBetaUrl: cleanEnvString(process.env.NEXT_PUBLIC_PLAY_BETA_URL),
    demoVideoUrl: cleanEnvString(process.env.NEXT_PUBLIC_DEMO_VIDEO_URL),
    waitlistWebhookUrl:
      cleanEnvString(process.env.WAITLIST_WEBHOOK_URL) ||
      cleanEnvString(process.env.NEXT_PUBLIC_WAITLIST_WEBHOOK_URL),
  },

  socials: {
    handle: "@duetooapp",
    youtube: "https://www.youtube.com/@duetooapp",
    x: "https://x.com/duetooapp",
    instagram: "https://www.instagram.com/duetooapp",
    tiktok: "https://www.tiktok.com/@duetooapp",
    linkedin: "https://www.linkedin.com/company/duetooapp",
    reddit: "https://www.reddit.com/user/duetooapp",
    facebook: "https://www.facebook.com/duetooapp",
  },
} as const;

export type SiteConfig = typeof siteConfig;
