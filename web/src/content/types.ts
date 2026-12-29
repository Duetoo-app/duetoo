import type { Locale } from "@/lib/utils";
import type { PlanId } from "@/config/site";

export type FeatureIconId = "extend" | "reverse" | "filedrop" | "license";
export type ComparisonStatus = "yes" | "no" | "partial";
export type RoadmapPlatformId = "windows_host" | "ipados_guest";
export type PricingCardId = "beta" | PlanId;

export interface NavDictionary {
  features: string;
  screens: string;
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
  headlineAccentParts?: [string, string] | [string];
  subheadline: string;
  primaryCta: string;
  secondaryCta: string;
  trustChecks: [string, string, string];
  nearbyPill: string;
  startLabel: string;
  videoToggleFilm: string;
  videoToggleTour: string;
  soundOn: string;
  soundOff: string;
  quickSteps: [
    { step: string; title: string; detail: string },
    { step: string; title: string; detail: string },
    { step: string; title: string; detail: string },
  ];
}

export interface ShowcaseGalleryDictionary {
  eyebrow: string;
  title: string;
  subtitle: string;
  recordingTodoLabel: string;
  items: Array<{
    id: "devices" | "displays" | "filedrop";
    label: string;
    caption: string;
    alt: string;
  }>;
}

export interface CoreFeatureItem {
  id: FeatureIconId;
  tag: string;
  badgeBeta?: string;
  title: string;
  description: string;
  alt: string;
}

export interface CoreFeaturesDictionary {
  eyebrow: string;
  title: string;
  subtitle: string;
  tabletChipsTitle: string;
  items: [CoreFeatureItem, CoreFeatureItem, CoreFeatureItem, CoreFeatureItem];
  betaStripTitle: string;
  betaStripItems: Array<{
    name: string;
    badge: string;
    description: string;
  }>;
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
  swipeHint: string;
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
  id: PlanId;
  name: string;
  badge?: string;
  saveBadge?: string;
  tagline: string;
  priceUsd: number;
  regularPriceUsd?: number;
  priceNote: string;
  renewalNote: string;
  features: string[];
  comingLater?: string[];
  comingLaterLabel?: string;
  cta: string;
}

export interface BetaTierCopy {
  id: "beta";
  name: string;
  badge: string;
  tagline: string;
  priceLabel: string;
  priceNote: string;
  features: string[];
  cta: string;
}

export interface PricingAndTrustDictionary {
  eyebrow: string;
  title: string;
  subtitle: string;
  scarcityZeroSold: string;
  scarcityWithSold: string;
  paymentMethods: string[];
  betaTier: BetaTierCopy;
  tiers: [TierCopy, TierCopy];
  modelNote: string;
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

export interface PlanCheckoutSummary {
  planId: PlanId;
  planName: string;
  priceUsd: number;
  regularPriceUsd?: number;
  offerSummary: string;
  title: string;
  subtitle: string;
  submitLabel: string;
  whatsappPrefill: string;
}

export interface CheckoutDrawerDictionary {
  closeLabel: string;
  plans: Record<PlanId, PlanCheckoutSummary>;
  waitlist: {
    emailLabel: string;
    emailPlaceholder: string;
    tabletLabel: string;
    tabletOptions: Array<{ value: string; label: string }>;
    submittingButton: string;
    successTitle: string;
    successBody: string;
    errorGeneric: string;
  };
  manual: {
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
    noAccountNote: string;
  };
  mor: {
    subtitle: string;
    ctaPrefix: string;
    instantDeliveryNote: string;
    refundReminder: string;
  };
}

export interface MakerAndProofDictionary {
  makerEyebrow: string;
  makerTitle: string;
  makerBody: string;
  makerNamePlaceholder: string;
  makerRolePlaceholder: string;
  proofEyebrow: string;
  proofTitle: string;
  proofPlaceholder: string;
}

export interface ClosingCtaDictionary {
  eyebrow: string;
  title: string;
  description: string;
  perks: string[];
  cta: string;
}

export interface BetaAndVoteDictionary {
  closing: ClosingCtaDictionary;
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
  seoTitle: string;
  seoDescription: string;
  backHome: string;
  eyebrow: string;
  title: string;
  subtitle: string;
  availabilityNotice: string;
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
  joinSubmitLabel: string;
}

export interface GuidesPageDictionary {
  seoTitle: string;
  seoDescription: string;
  backHome: string;
  eyebrow: string;
  title: string;
  subtitle: string;
  guides: Array<{
    slug: string;
    badge: string;
    title: string;
    summary: string;
    steps: string[];
  }>;
  betaCta: string;
}

export interface LegalPageDictionary {
  seoTitle: string;
  seoDescription: string;
  backHome: string;
  draftNotice: string;
  title: string;
  lastUpdated: string;
  sections: Array<{
    heading: string;
    body: string;
  }>;
}

export interface FooterDictionary {
  tagline: string;
  guidesLabel: string;
  betaLabel: string;
  privacyLabel: string;
  termsLabel: string;
  supportEmailLabel: string;
  supportTodoLabel: string;
  whatsappLabel: string;
  copyright: string;
  localPrivacyNote: string;
}

export interface SeoDictionary {
  title: string;
  description: string;
}

export interface SiteDictionary {
  locale: Locale;
  seo: SeoDictionary;
  nav: NavDictionary;
  hero: HeroDictionary;
  gallery: ShowcaseGalleryDictionary;
  features: CoreFeaturesDictionary;
  comparison: ComparisonDictionary;
  pricing: PricingAndTrustDictionary;
  checkout: CheckoutDrawerDictionary;
  makerAndProof: MakerAndProofDictionary;
  betaAndVote: BetaAndVoteDictionary;
  faq: FaqDictionary;
  betaPage: BetaPageDictionary;
  guidesPage: GuidesPageDictionary;
  privacyPage: LegalPageDictionary;
  termsPage: LegalPageDictionary;
  footer: FooterDictionary;
}
