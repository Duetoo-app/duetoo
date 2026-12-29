import {
  buildWhatsAppUrl,
  cleanEnvString,
  cleanPhoneDigits,
  parseBoundedInt,
} from "@/lib/utils";

export type CheckoutMode = "waitlist" | "manual" | "mor";
export type SigningStatus = "unsigned_beta" | "notarized";
export type PlanId = "standard" | "pro";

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
 * Single canonical SITE_URL env var (falls back to NEXT_PUBLIC_SITE_URL,
 * then the current Vercel deployment URL — never the unresolved duetoo.app domain).
 */
const siteUrl = (
  cleanEnvString(process.env.SITE_URL) ||
  cleanEnvString(process.env.NEXT_PUBLIC_SITE_URL) ||
  "https://duetoo-landing.vercel.app"
).replace(/\/$/, "");

const effectiveCheckoutMode: CheckoutMode =
  configuredCheckoutMode === "mor" && !checkoutUrl
    ? "waitlist"
    : configuredCheckoutMode === "manual" && !hasAnyManualChannel
      ? "waitlist"
      : configuredCheckoutMode;

const founderCap = 100;
const soldCount = parseBoundedInt(
  process.env.NEXT_PUBLIC_FOUNDER_SOLD_COUNT,
  0,
  0,
  founderCap
);

export const siteConfig = {
  name: "Duetoo",
  displayName: "Duetoo",
  siteUrl,

  checkoutMode: effectiveCheckoutMode,
  configuredCheckoutMode,
  signingStatus,

  /**
   * Actual deployment targets and versions read from:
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
    founderPrice: 19,
    founderPriceEgp,
    regularPrice: 59,
    standardPrice: 29,
    standardRenewalPrice: 15,
    proPrice: 59,
    proRenewalPrice: 25,
    founderCap,
    soldCount,
    remainingCount: Math.max(0, founderCap - soldCount),
    refundWindowDays: 14,
    macsPerLicense: 2,
    devicesPerLicense: {
      en: "2 Macs + multiple personal Android tablets",
      ar: "جهازي ماك + أجهزة تابلت أندرويد متعددة للاستخدام الشخصي",
    },
    tiers: [
      {
        id: "standard" as PlanId,
        priceUsd: 29,
        renewalUsdPerYear: 15,
        featured: false,
      },
      {
        id: "pro" as PlanId,
        priceUsd: 59,
        founderPriceUsd: 19,
        renewalUsdPerYear: 25,
        featured: true,
      },
    ] as const,
  },

  /**
   * Consistent demo device name across copy, alt text, and UI showcases.
   */
  demoDeviceName: "Huawei MatePad 11 (TXZ-W09)",

  media: {
    // Optimized <1MB MP4 + WebM hero film
    // TODO: replace with real device capture (current film contains rendered bedroom scene with Batman logo & "Alexandria" wall text)
    heroVideoMp4:
      cleanEnvString(process.env.NEXT_PUBLIC_DEMO_VIDEO_URL) ||
      "/brand/media/final-vid-web.mp4",
    heroVideoWebm: "/brand/media/final-vid-web.webm",
    heroPosterUrl: "/brand/media/final-vid-poster.webp",
    // Actual macOS Control Center product captures (WebP)
    shotDisplays: "/brand/screenshots/mac-displays.webp",
    shotDevices: "/brand/screenshots/mac-devices.webp",
    shotFileDrop: "/brand/screenshots/mac-filedrop.webp",
    shotTabletThumb: "/brand/screenshots/tablet-reverse-thumbnail.webp",
    // TODO: replace with real device capture (rendered bedroom background shows Batman logo & "Alexandria" wall text)
    shotReverseCast: "/brand/screenshots/mac-reverse-cast.webp",
    // TODO: replace with real device capture (rendered bedroom background shows Batman logo & "Alexandria" wall text)
    shotTabletExtended: "/brand/screenshots/tablet-extended.webp",
    // Per-language OpenGraph preview images (1200x630)
    ogEn: "/brand/og-en.png",
    ogAr: "/brand/og-ar.png",
  },

  tabletMatrix: [
    {
      id: "huawei",
      brandEn: "Huawei MatePad",
      brandAr: "Huawei MatePad",
      noteEn: "Direct APK · Works without Google Play Services (HarmonyOS & Android)",
      noteAr: "ملف APK مباشر · يعمل بدون خدمات جوجل (HarmonyOS وأندرويد)",
      highlightDirectApk: true,
    },
    {
      id: "samsung",
      brandEn: "Samsung Galaxy Tab",
      brandAr: "Samsung Galaxy Tab",
      noteEn: "S / FE / A series · Wi-Fi & low-latency USB-C",
      noteAr: "فئات S و FE و A · اتصال محلي عبر Wi-Fi أو USB-C بزمن استجابة منخفض",
      highlightDirectApk: false,
    },
    {
      id: "xiaomi",
      brandEn: "Xiaomi / Redmi Pad",
      brandAr: "Xiaomi / Redmi Pad",
      noteEn: "HyperOS & MIUI Pad · Extended macOS display",
      noteAr: "أنظمة HyperOS و MIUI · شاشة ممتدة للماك",
      highlightDirectApk: false,
    },
    {
      id: "lenovo",
      brandEn: "Lenovo Tab",
      brandAr: "Lenovo Tab",
      noteEn: "Tab P / M / Legion · Android 8.0+ (API 26+)",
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
    macDmgUrl: cleanEnvString(process.env.NEXT_PUBLIC_MAC_DMG_URL),
    androidApkUrl: cleanEnvString(process.env.NEXT_PUBLIC_ANDROID_APK_URL),
    playBetaUrl: cleanEnvString(process.env.NEXT_PUBLIC_PLAY_BETA_URL),
    demoVideoUrl: cleanEnvString(process.env.NEXT_PUBLIC_DEMO_VIDEO_URL),
    waitlistWebhookUrl:
      cleanEnvString(process.env.WAITLIST_WEBHOOK_URL) ||
      cleanEnvString(process.env.NEXT_PUBLIC_WAITLIST_WEBHOOK_URL),
  },
} as const;

export type SiteConfig = typeof siteConfig;
