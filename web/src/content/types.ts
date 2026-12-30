import type { Locale } from "@/lib/utils";

export type DemoModeId = "extend" | "reverse" | "filedrop";
export type FeatureIconId = "extend" | "reverse" | "filedrop" | "license";
export type ComparisonStatus = "yes" | "no" | "partial";
export type RoadmapPlatformId = "windows_host" | "ipados_guest";

export interface NavDictionary {
  demo: string;
  features: string;
  compare: string;
  pricing: string;
  beta: string;
  cta: string;
  switchLangLabel: string;
  switchLangHref: string;
}

export interface HeroDictionary {
  badge: string;
  headline: string;
  headlineAccent: string;
  subheadline: string;
  primaryCta: string;
  secondaryCta: string;
  trustLine: string;
  clips: {
    reel: string;
    extend: string;
    reverseDrop: string;
  };
  quickSteps: [
    { step: string; title: string; detail: string },
    { step: string; title: string; detail: string },
    { step: string; title: string; detail: string },
  ];
}

export interface InteractiveDemoDictionary {
  eyebrow: string;
  title: string;
  subtitle: string;
  macLabel: string;
  tabletLabel: string;
  connectionPill: string;
  modes: Record<
    DemoModeId,
    {
      tab: string;
      badge: string;
      caption: string;
      actionButton: string;
      activeStateLabel: string;
    }
  >;
  mockUi: {
    macWindowTitle: string;
    macCodeTitle: string;
    tabletReadyLabel: string;
    reverseWindowTitle: string;
    reverseChromeHint: string;
    reverseReplyPlaceholder: string;
    reverseReplySent: string;
    fileName: string;
    fileSize: string;
    fileDropPrompt: string;
    fileSavedToastTitle: string;
    fileSavedToastPath: string;
  };
}

export interface CoreFeaturesDictionary {
  eyebrow: string;
  title: string;
  subtitle: string;
  items: [
    CoreFeatureItem,
    CoreFeatureItem,
    CoreFeatureItem,
    CoreFeatureItem,
  ];
}

export interface CoreFeatureItem {
  id: FeatureIconId;
  tag: string;
  title: string;
  description: string;
}

export interface ComparisonRow {
  feature: string;
  sidecar: { status: ComparisonStatus; text: string };
  phoneLink: { status: ComparisonStatus; text: string };
  ecosystems: { status: ComparisonStatus; text: string };
  duetoo: { status: ComparisonStatus; text: string };
}

export interface ComparisonDictionary {
  eyebrow: string;
  title: string;
  subtitle: string;
  columns: {
    feature: string;
    sidecar: string;
    phoneLink: string;
    ecosystems: string;
    duetoo: string;
  };
  rows: ComparisonRow[];
  candidNote: string;
}

export interface TierCopy {
  id: "standard" | "pro";
  name: string;
  badge?: string;
  tagline: string;
  priceNote: string;
  renewalNote: string;
  features: string[];
  cta: string;
}

export interface PricingAndTrustDictionary {
  eyebrow: string;
  title: string;
  subtitle: string;
  offerBadge: string;
  planName: string;
  oneTimeLabel: string;
  regularPricePrefix: string;
  scarcityZeroSold: string;
  scarcityWithSold: string;
  ctaWaitlist: string;
  ctaBuyNow: string;
  paymentMethodsHint: string;
  tiers: [TierCopy, TierCopy];
  modelNote: string;
  includedBullets: string[];
  refundHeadline: string;
  refundBody: string;
  specsTitle: string;
  specs: {
    macosLabel: string;
    macosValue: string;
    androidLabel: string;
    androidValue: string;
    versionLabel: string;
    versionValue: string;
    licenseLabel: string;
    signingLabel: string;
    signingNotarized: string;
    signingUnsignedBadge: string;
    signingUnsignedToggle: string;
    signingUnsignedExplanation: string;
    tabletsTitle: string;
  };
}

export interface CheckoutDrawerDictionary {
  closeLabel: string;
  offerSummary: string;
  waitlist: {
    title: string;
    subtitle: string;
    emailLabel: string;
    emailPlaceholder: string;
    tabletLabel: string;
    tabletOptions: Array<{ value: string; label: string }>;
    submitButton: string;
    submittingButton: string;
    successTitle: string;
    successBody: string;
    errorGeneric: string;
  };
  manual: {
    title: string;
    subtitle: string;
    methodsLabel: string;
    cardCta: string;
    cardSubnote: string;
    instapayTitle: string;
    instapayCopy: string;
    instapayCopied: string;
    instapayOpenApp: string;
    paypalCta: string;
    directTransferNote: string;
    step2Title: string;
    step2Body: string;
    step2WhatsappCta: string;
    step2EmailFallback: string;
    step3Title: string;
    step3Body: string;
    whatsappPrefill: string;
    noAccountNote: string;
  };
  mor: {
    title: string;
    subtitle: string;
    cta: string;
    instantDeliveryNote: string;
    refundReminder: string;
  };
}

export interface BetaAndVoteDictionary {
  beta: {
    eyebrow: string;
    title: string;
    description: string;
    perks: string[];
    cta: string;
  };
  vote: {
    eyebrow: string;
    title: string;
    subtitle: string;
    options: Record<
      RoadmapPlatformId,
      {
        title: string;
        subtitle: string;
      }
    >;
    emailPlaceholder: string;
    submitButton: string;
    submittingButton: string;
    successMessage: string;
  };
}

export interface FaqDictionary {
  eyebrow: string;
  title: string;
  subtitle: string;
  items: Array<{
    question: string;
    answer: string;
  }>;
}

export interface BetaPageDictionary {
  backHome: string;
  eyebrow: string;
  title: string;
  subtitle: string;
  channelsTitle: string;
  channels: {
    macDmg: {
      title: string;
      badge: string;
      description: string;
      ctaReady: string;
      ctaPending: string;
    };
    huaweiApk: {
      title: string;
      badge: string;
      description: string;
      ctaReady: string;
      ctaPending: string;
    };
    googlePlay: {
      title: string;
      badge: string;
      description: string;
      ctaReady: string;
      ctaPending: string;
    };
  };
  stepsTitle: string;
  steps: Array<{
    title: string;
    body: string;
  }>;
  joinCardTitle: string;
  joinCardSubtitle: string;
}

export interface GuidesPageDictionary {
  backHome: string;
  eyebrow: string;
  title: string;
  subtitle: string;
  upcomingBadge: string;
  plannedTopics: Array<{
    slug: string;
    title: string;
    summary: string;
  }>;
}

export interface FooterDictionary {
  tagline: string;
  guidesLabel: string;
  betaLabel: string;
  supportEmailLabel: string;
  whatsappLabel: string;
  copyright: string;
  localPrivacyNote: string;
}

export interface SeoDictionary {
  title: string;
  description: string;
  ogTitle: string;
  ogDescription: string;
}

export interface SiteDictionary {
  locale: Locale;
  seo: SeoDictionary;
  nav: NavDictionary;
  hero: HeroDictionary;
  demo: InteractiveDemoDictionary;
  features: CoreFeaturesDictionary;
  comparison: ComparisonDictionary;
  pricing: PricingAndTrustDictionary;
  checkout: CheckoutDrawerDictionary;
  betaAndVote: BetaAndVoteDictionary;
  faq: FaqDictionary;
  betaPage: BetaPageDictionary;
  guidesPage: GuidesPageDictionary;
  footer: FooterDictionary;
}
