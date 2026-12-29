"use client";

import { useState } from "react";
import { Check, ChevronDown, ShieldAlert } from "lucide-react";
import { siteConfig, type PlanId } from "@/config/site";
import type { SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { CopperButton } from "@/components/ui/CopperButton";
import { BilingualText, PriceTag } from "@/components/ui/PriceTag";
import { SectionHeader } from "@/components/ui/SectionHeader";

interface PricingAndTrustProps {
  dict: SiteDictionary;
  onOpenCheckout: (planId: PlanId) => void;
}

export function PricingAndTrust({ dict, onOpenCheckout }: PricingAndTrustProps) {
  const [gatekeeperOpen, setGatekeeperOpen] = useState(false);
  const { pricing, signingStatus, tabletMatrix } = siteConfig;

  const scarcityText =
    pricing.soldCount === 0
      ? dict.pricing.scarcityZeroSold
      : dict.pricing.scarcityWithSold;

  const progressPct =
    pricing.soldCount > 0
      ? Math.min(100, Math.round((pricing.soldCount / pricing.founderCap) * 100))
      : 0;

  // Mobile: Pro first; desktop: Beta | Standard | Pro with Pro featured
  const paidTiers = dict.pricing.tiers;
  const proTier = paidTiers.find((t) => t.id === "pro")!;
  const otherTiers = paidTiers.filter((t) => t.id !== "pro");

  return (
    <section id="pricing" className="py-14 sm:py-20 scroll-mt-20">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <SectionHeader
          eyebrow={dict.pricing.eyebrow}
          title={dict.pricing.title}
          subtitle={dict.pricing.subtitle}
          className="max-w-3xl"
        />

        <div className="mt-10 grid grid-cols-1 gap-5 md:grid-cols-3 md:grid-rows-[auto_auto_auto_1fr] md:gap-x-5 md:gap-y-0 md:items-stretch">
          {/* Pro first on mobile via order */}
          <PricingCardPro
            dict={dict}
            tier={proTier}
            scarcityText={scarcityText}
            progressPct={progressPct}
            onOpenCheckout={onOpenCheckout}
            className="order-1 md:order-3"
          />

          <BetaCard dict={dict} className="order-3 md:order-1" />

          {otherTiers.map((tier) => (
            <PricingCardStandard
              key={tier.id}
              dict={dict}
              tier={tier}
              onOpenCheckout={onOpenCheckout}
              className="order-2 md:order-2"
            />
          ))}
        </div>

        {/* Payment chips + guarantee line */}
        <div className="mt-6 flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
          <div className="flex flex-wrap gap-2">
            {dict.pricing.paymentMethods.map((method) => (
              <span
                key={method}
                dir="ltr"
                className="rounded-full border border-cream/15 bg-elevated px-3 py-1.5 text-body-min font-medium text-muted"
              >
                {method}
              </span>
            ))}
          </div>
          <p className="inline-flex items-center gap-2 text-body-min text-muted sm:text-sm">
            <Check className="h-4 w-4 shrink-0 text-success" />
            <span>
              <BilingualText text={dict.pricing.refundHeadline} />
            </span>
          </p>
        </div>
        <p className="mt-2 text-body-min text-muted">{dict.pricing.modelNote}</p>

        {/* Flat specs — no heavy bordered box */}
        <div className="mt-10">
          <div className="arc-divider mb-8" />
          <h4 className="text-center text-body-min font-semibold uppercase tracking-wide text-cta">
            {dict.pricing.specsTitle}
          </h4>

          <div className="mt-6 grid grid-cols-1 gap-6 sm:grid-cols-2 lg:grid-cols-4">
            <SpecBlock
              label={dict.pricing.specs.macosLabel}
              value={dict.pricing.specs.macosValue}
            />
            <SpecBlock
              label={dict.pricing.specs.androidLabel}
              value={dict.pricing.specs.androidValue}
            />
            <SpecBlock
              label={dict.pricing.specs.licenseLabel}
              value={pricing.devicesPerLicense[dict.locale]}
            />
            <div>
              <p className="text-body-min font-medium text-muted">
                {dict.pricing.specs.signingLabel}
              </p>
              {signingStatus === "notarized" ? (
                <p className="mt-1 text-sm font-medium text-cream">
                  {dict.pricing.specs.signingNotarized}
                </p>
              ) : (
                <div>
                  <p className="mt-1 inline-flex items-center gap-1.5 text-sm font-medium text-cream">
                    <ShieldAlert className="h-3.5 w-3.5 text-cta" />
                    {dict.pricing.specs.signingUnsignedBadge}
                  </p>
                  <button
                    type="button"
                    onClick={() => setGatekeeperOpen((v) => !v)}
                    aria-expanded={gatekeeperOpen}
                    className="mt-1 inline-flex items-center gap-1 text-body-min font-medium text-cta hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cta rounded"
                  >
                    <span>{dict.pricing.specs.signingUnsignedToggle}</span>
                    <ChevronDown
                      className={cn(
                        "h-3.5 w-3.5 transition-transform",
                        gatekeeperOpen && "rotate-180"
                      )}
                    />
                  </button>
                  {gatekeeperOpen && (
                    <p className="mt-2 rounded-xl bg-elevated p-3 text-body-min leading-relaxed text-muted">
                      {dict.pricing.specs.signingUnsignedExplanation}
                    </p>
                  )}
                </div>
              )}
            </div>
          </div>

          <div className="mt-8">
            <p className="text-body-min font-medium text-muted">
              {dict.pricing.specs.tabletsTitle}
            </p>
            <div className="mt-3 flex flex-wrap gap-2">
              {tabletMatrix.map((item) => (
                <span
                  key={item.id}
                  className={cn(
                    "rounded-full border px-3.5 py-1.5 text-body-min font-medium",
                    item.highlightDirectApk
                      ? "border-cta/30 bg-elevated text-cream"
                      : "border-cream/10 bg-surface text-muted"
                  )}
                >
                  {dict.locale === "ar" ? item.brandAr : item.brandEn}
                </span>
              ))}
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}

function SpecBlock({ label, value }: { label: string; value: string }) {
  return (
    <div>
      <p className="text-body-min font-medium text-muted">{label}</p>
      <p className="mt-1 text-sm font-medium text-cream">
        <BilingualText text={value} />
      </p>
    </div>
  );
}

function BetaCard({
  dict,
  className,
}: {
  dict: SiteDictionary;
  className?: string;
}) {
  const tier = dict.pricing.betaTier;
  return (
    <div
      className={cn(
        "flex flex-col rounded-3xl border border-cream/10 bg-elevated p-6 sm:p-7 shadow-card md:row-span-4 md:grid md:grid-rows-subgrid",
        className
      )}
    >
      <div>
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h3 className="font-display text-xl text-cream">{tier.name}</h3>
          <span className="rounded-full border border-info/35 bg-info/10 px-3 py-1 text-body-min font-medium text-info">
            {tier.badge}
          </span>
        </div>
        <p className="mt-2 text-sm text-muted">{tier.tagline}</p>
      </div>

      <div
        className={cn(
          "mt-5 pb-5",
          dict.locale === "ar" ? "text-right" : "text-left"
        )}
      >
        <p className="text-3xl font-bold tracking-tight text-cream sm:text-4xl">
          {tier.priceLabel}
        </p>
        <p className="mt-1.5 text-body-min text-muted">
          <BilingualText text={tier.priceNote} />
        </p>
      </div>

      <CopperButton
        href={`/beta?lang=${dict.locale}`}
        size="lg"
        variant="ghost"
        fullWidth
      >
        {tier.cta}
      </CopperButton>

      <ul className="mt-5 space-y-2.5">
        {tier.features.map((feat) => (
          <li key={feat} className="flex items-start gap-2.5 text-sm text-cream/90">
            <span className="mt-0.5 flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-cream/10 text-cream">
              <Check className="h-3.5 w-3.5" />
            </span>
            <span>{feat}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}

function PricingCardStandard({
  dict,
  tier,
  onOpenCheckout,
  className,
}: {
  dict: SiteDictionary;
  tier: SiteDictionary["pricing"]["tiers"][number];
  onOpenCheckout: (planId: PlanId) => void;
  className?: string;
}) {
  return (
    <div
      className={cn(
        "flex flex-col rounded-3xl border border-cream/10 bg-elevated p-6 sm:p-7 shadow-card md:row-span-4 md:grid md:grid-rows-subgrid",
        className
      )}
    >
      <div>
        <h3 className="font-display text-xl text-cream">{tier.name}</h3>
        <p className="mt-2 text-sm text-muted">{tier.tagline}</p>
      </div>

      <div
        className={cn(
          "mt-5 pb-5",
          dict.locale === "ar" ? "text-right" : "text-left"
        )}
      >
        <div
          className={cn(
            "flex items-baseline gap-3",
            dict.locale === "ar" && "justify-end"
          )}
          dir="ltr"
        >
          <span className="text-3xl font-bold tracking-tight text-cream sm:text-4xl">
            <PriceTag amount={tier.priceUsd} />
          </span>
          <span className="text-body-min font-semibold uppercase text-muted">
            {siteConfig.pricing.currency}
          </span>
        </div>
        <p className="mt-1.5 text-body-min font-medium text-cream/90">
          <BilingualText text={tier.priceNote} />
        </p>
        <p className="mt-1 text-body-min text-muted">
          <BilingualText text={tier.renewalNote} />
        </p>
      </div>

      <CopperButton
        size="lg"
        variant="ghost"
        fullWidth
        onClick={() => onOpenCheckout(tier.id)}
      >
        <BilingualText text={tier.cta} />
      </CopperButton>

      <ul className="mt-5 space-y-2.5">
        {tier.features.map((feat) => (
          <li key={feat} className="flex items-start gap-2.5 text-sm text-cream/90">
            <span className="mt-0.5 flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-cream/10 text-cream">
              <Check className="h-3.5 w-3.5" />
            </span>
            <span>{feat}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}

function PricingCardPro({
  dict,
  tier,
  scarcityText,
  progressPct,
  onOpenCheckout,
  className,
}: {
  dict: SiteDictionary;
  tier: SiteDictionary["pricing"]["tiers"][number];
  scarcityText: string;
  progressPct: number;
  onOpenCheckout: (planId: PlanId) => void;
  className?: string;
}) {
  return (
    <div
      className={cn(
        "relative flex flex-col overflow-hidden rounded-3xl border border-cta/45 bg-elevated p-6 sm:p-7 shadow-pro-glow md:row-span-4 md:grid md:grid-rows-subgrid",
        className
      )}
    >
      <div className="relative">
        <div
          aria-hidden
          className="pointer-events-none absolute inset-x-0 top-0 -mx-6 -mt-6 h-24 bg-gradient-to-b from-cta/15 to-transparent sm:-mx-7 sm:-mt-7"
        />
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h3 className="font-display text-xl text-cream">{tier.name}</h3>
          <div className="flex flex-wrap gap-2">
            {tier.saveBadge && (
              <span className="rounded-full border border-success/35 bg-success/10 px-3 py-1 text-body-min font-medium text-success">
                <BilingualText text={tier.saveBadge} />
              </span>
            )}
            {tier.badge && (
              <span className="rounded-full border border-cta/35 bg-cta/10 px-3 py-1 text-body-min font-medium text-cta">
                <BilingualText text={tier.badge} />
              </span>
            )}
          </div>
        </div>
        <p className="mt-2 text-sm text-muted">{tier.tagline}</p>
      </div>

      <div
        className={cn(
          "relative mt-5 pb-5",
          dict.locale === "ar" ? "text-right" : "text-left"
        )}
      >
        <div
          className={cn(
            "flex items-baseline gap-3",
            dict.locale === "ar" && "justify-end"
          )}
          dir="ltr"
        >
          {tier.regularPriceUsd && (
            <span className="text-lg font-medium text-muted line-through">
              <PriceTag amount={tier.regularPriceUsd} />
            </span>
          )}
          <span className="text-3xl font-bold tracking-tight text-cream sm:text-4xl">
            <PriceTag amount={tier.priceUsd} />
          </span>
          <span className="text-body-min font-semibold uppercase text-muted">
            {siteConfig.pricing.currency}
          </span>
        </div>
        <p className="mt-1.5 text-body-min font-medium text-cream/90">
          <BilingualText text={tier.priceNote} />
        </p>
        <p className="mt-1 text-body-min text-muted">
          <BilingualText text={tier.renewalNote} />
        </p>
        <div className="mt-3">
          <p className="text-body-min font-medium text-cta">
            <BilingualText text={scarcityText} />
          </p>
          {progressPct > 0 && (
            <div className="mt-2 h-1.5 w-full overflow-hidden rounded-full bg-bg">
              <div
                style={{ width: `${progressPct}%` }}
                className="h-full rounded-full bg-cta"
              />
            </div>
          )}
        </div>
      </div>

      <CopperButton
        size="lg"
        variant="primary"
        fullWidth
        onClick={() => onOpenCheckout(tier.id)}
      >
        <BilingualText text={tier.cta} />
      </CopperButton>

      <div>
        <ul className="mt-5 space-y-2.5">
          {tier.features.map((feat) => (
            <li key={feat} className="flex items-start gap-2.5 text-sm text-cream/90">
              <span className="mt-0.5 flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-cta/20 text-cta">
                <Check className="h-3.5 w-3.5" />
              </span>
              <span>{feat}</span>
            </li>
          ))}
        </ul>

        {tier.comingLater && tier.comingLater.length > 0 && (
          <div className="mt-4 border-t border-cream/10 pt-4">
            <p className="text-body-min font-semibold text-muted">
              {tier.comingLaterLabel}
            </p>
            <ul className="mt-2 space-y-2">
              {tier.comingLater.map((item) => (
                <li
                  key={item}
                  className="flex items-start gap-2.5 text-body-min text-muted sm:text-sm"
                >
                  <span className="mt-0.5 flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-cream/5 text-muted">
                    <Check className="h-3.5 w-3.5" />
                  </span>
                  <span>{item}</span>
                </li>
              ))}
            </ul>
          </div>
        )}
      </div>
    </div>
  );
}
