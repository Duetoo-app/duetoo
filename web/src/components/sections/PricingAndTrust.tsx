"use client";

import { useState } from "react";
import {
  Check,
  ChevronDown,
  Cpu,
  Laptop,
  ShieldAlert,
  ShieldCheck,
  Sparkles,
  Tablet,
} from "lucide-react";
import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { CopperButton } from "@/components/ui/CopperButton";
import { Pill } from "@/components/ui/Pill";
import { SectionHeader } from "@/components/ui/SectionHeader";
import { SmartDownloadButton } from "@/components/ui/SmartDownloadButton";

interface PricingAndTrustProps {
  dict: SiteDictionary;
  onOpenCheckout: () => void;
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

  return (
    <section id="pricing" className="py-14 sm:py-20 scroll-mt-20">
      <div className="mx-auto max-w-5xl px-4 sm:px-6">
        <SectionHeader
          eyebrow={dict.pricing.eyebrow}
          title={dict.pricing.title}
          subtitle={dict.pricing.subtitle}
        />

        {/* 60-Day Free Open Beta Banner */}
        <div className="mt-8 flex flex-col items-start justify-between gap-4 rounded-2xl border border-[#34D399]/35 bg-gradient-to-r from-[#14201C] via-[#17191E] to-[#1D1914] p-5 sm:flex-row sm:items-center sm:p-6">
          <div>
            <div className="inline-flex items-center gap-2 rounded-full bg-[#34D399]/15 px-3 py-0.5 text-xs font-semibold text-[#34D399]">
              <Sparkles className="h-3.5 w-3.5" aria-hidden="true" />
              <span>
                {dict.locale === "ar"
                  ? "البيتا المفتوحة — مجانًا بالكامل لأول 1,000 مستخدم"
                  : "Open Beta — 100% Free for the First 1,000 Users"}
              </span>
            </div>
            <h3 className="mt-2 text-lg font-bold text-[#F4F1EA] sm:text-xl">
              {dict.locale === "ar"
                ? "60 يوم استخدام مجاني بالكامل بدون بطاقة بنكية · شامل كل التحديثات"
                : "60 Days Completely Free (No Credit Card) · Every Pro Feature & Update Included"}
            </h3>
            <p className="mt-1 text-xs text-[#A7A6A3] sm:text-sm">
              {dict.locale === "ar"
                ? "استخدم Duetoo يوميًا على مكتبك لمدة شهرين كاملين مجانًا. وبعد الـ 60 يوم، اختر بين اشتراك ميكرو ($2/شهر) أو امتلاك رخصة المؤسسين مرة واحدة."
                : "Live with Duetoo on your desk for 60 full days — zero card required. After 60 days, pick painless $2/mo micro-pricing or lock in a one-time Founder license."}
            </p>
          </div>
          <SmartDownloadButton
            locale={dict.locale}
            size="md"
            className="shrink-0"
            showSecondaryHint={false}
          />
        </div>

        {/* Dual-Track Pricing Cards (Micro Annual $2/mo vs Founder Lifetime $19) */}
        <div className="mt-10 grid grid-cols-1 gap-5 md:grid-cols-2">
          {dict.pricing.tiers.map((tier) => {
            const isPro = tier.id === "pro";
            const displayPrice = isPro ? pricing.founderPrice : pricing.annualMonthlyPrice;

            return (
              <div
                key={tier.id}
                className={cn(
                  "flex flex-col justify-between rounded-3xl border p-6 sm:p-8 shadow-card",
                  isPro
                    ? "border-[#E7A15A]/45 bg-[#1A1B1F]"
                    : "border-[#F4F1EA]/[0.09] bg-[#1A1B1F]/80"
                )}
              >
                <div>
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <h3 className="text-xl font-semibold text-[#F4F1EA]">
                      {tier.name}
                    </h3>
                    {tier.badge && <Pill>{tier.badge}</Pill>}
                  </div>

                  <p className="mt-2 text-sm text-[#A7A6A3]">{tier.tagline}</p>

                  <div className="mt-5 border-b border-[#F4F1EA]/[0.08] pb-5">
                    <div className="flex items-baseline gap-3" dir="ltr">
                      {isPro && (
                        <span className="text-lg font-medium text-[#6E6E73] line-through">
                          ${pricing.proPrice}
                        </span>
                      )}
                      <span
                        className={cn(
                          "text-4xl sm:text-5xl font-bold tracking-tight",
                          isPro
                            ? "bg-gradient-to-r from-[#F4F1EA] to-[#E7A15A] bg-clip-text text-transparent"
                            : "text-[#F4F1EA]"
                        )}
                      >
                        ${displayPrice}
                      </span>
                      <span className="text-xs font-semibold uppercase text-[#A7A6A3]">
                        {isPro ? pricing.currency : `${pricing.currency} / mo`}
                      </span>
                    </div>
                    <p className="mt-1.5 text-xs font-medium text-[#F4F1EA]/85">
                      {tier.priceNote}
                    </p>
                    <p className="mt-1 text-xs text-[#A7A6A3]">
                      {tier.renewalNote}
                    </p>

                    {isPro && (
                      <div className="mt-3">
                        <p className="text-xs font-medium text-[#E7A15A]">
                          {scarcityText}
                        </p>
                        {pricing.soldCount > 0 && (
                          <div className="mt-2 h-1.5 w-full overflow-hidden rounded-full bg-[#101114]">
                            <div
                              style={{ width: `${progressPct}%` }}
                              className="h-full rounded-full bg-gradient-to-r from-[#F4F1EA] to-[#E7A15A]"
                            />
                          </div>
                        )}
                      </div>
                    )}
                  </div>

                  <ul className="mt-5 space-y-2.5">
                    {tier.features.map((feat) => (
                      <li
                        key={feat}
                        className="flex items-start gap-2.5 text-sm text-[#F4F1EA]/90"
                      >
                        <span
                          className={cn(
                            "mt-0.5 flex h-5 w-5 shrink-0 items-center justify-center rounded-full",
                            isPro
                              ? "bg-[#E7A15A]/20 text-[#E7A15A]"
                              : "bg-[#F4F1EA]/10 text-[#F4F1EA]"
                          )}
                        >
                          <Check className="h-3.5 w-3.5" />
                        </span>
                        <span>{feat}</span>
                      </li>
                    ))}
                  </ul>
                </div>

                <div className="mt-7">
                  <CopperButton
                    size="lg"
                    variant={isPro ? "primary" : "ghost"}
                    fullWidth
                    onClick={onOpenCheckout}
                  >
                    {isPro && <Sparkles className="h-4 w-4" />}
                    <span>{tier.cta}</span>
                  </CopperButton>
                </div>
              </div>
            );
          })}
        </div>

        {/* Buy-Once Model Note + Payment Methods + 14-Day Guarantee */}
        <div className="mt-6 rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F]/70 p-5 sm:p-6">
          <div className="flex flex-col justify-between gap-4 md:flex-row md:items-center">
            <div className="flex items-start gap-3 max-w-2xl">
              <ShieldCheck className="mt-0.5 h-5 w-5 shrink-0 text-[#E7A15A]" />
              <div>
                <p className="text-sm font-semibold text-[#F4F1EA]">
                  {dict.pricing.refundHeadline}
                </p>
                <p className="mt-1 text-xs leading-relaxed text-[#A7A6A3]">
                  {dict.pricing.modelNote} {dict.pricing.refundBody}
                </p>
              </div>
            </div>
            <p className="shrink-0 text-xs font-medium text-[#E7A15A]">
              {dict.pricing.paymentMethodsHint}
            </p>
          </div>
        </div>

        {/* Explicit Trust & System Specs Box */}
        <div className="mt-6 rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#101114]/90 p-5 sm:p-6">
          <h4 className="text-xs font-semibold uppercase tracking-wider text-[#E7A15A]">
            {dict.pricing.specsTitle}
          </h4>

          <div className="mt-4 grid grid-cols-1 gap-4 sm:grid-cols-2">
            <div className="flex items-start gap-3">
              <Laptop className="mt-0.5 h-4 w-4 shrink-0 text-[#A7A6A3]" />
              <div>
                <p className="text-xs font-medium text-[#A7A6A3]">
                  {dict.pricing.specs.macosLabel}
                </p>
                <p className="mt-0.5 text-xs sm:text-sm font-medium text-[#F4F1EA]">
                  {dict.pricing.specs.macosValue}
                </p>
              </div>
            </div>

            <div className="flex items-start gap-3">
              <Tablet className="mt-0.5 h-4 w-4 shrink-0 text-[#A7A6A3]" />
              <div>
                <p className="text-xs font-medium text-[#A7A6A3]">
                  {dict.pricing.specs.androidLabel}
                </p>
                <p className="mt-0.5 text-xs sm:text-sm font-medium text-[#F4F1EA]">
                  {dict.pricing.specs.androidValue}
                </p>
              </div>
            </div>

            <div className="flex items-start gap-3">
              <Cpu className="mt-0.5 h-4 w-4 shrink-0 text-[#A7A6A3]" />
              <div>
                <p className="text-xs font-medium text-[#A7A6A3]">
                  {dict.pricing.specs.licenseLabel} · {dict.pricing.specs.versionLabel}
                </p>
                <p className="mt-0.5 text-xs sm:text-sm font-medium text-[#F4F1EA]">
                  {pricing.devicesPerLicense[dict.locale]} ·{" "}
                  <span className="text-[#A7A6A3]">{dict.pricing.specs.versionValue}</span>
                </p>
              </div>
            </div>

            <div className="flex items-start gap-3">
              {signingStatus === "notarized" ? (
                <ShieldCheck className="mt-0.5 h-4 w-4 shrink-0 text-[#E7A15A]" />
              ) : (
                <ShieldAlert className="mt-0.5 h-4 w-4 shrink-0 text-[#E7A15A]" />
              )}
              <div className="min-w-0 flex-1">
                <p className="text-xs font-medium text-[#A7A6A3]">
                  {dict.pricing.specs.signingLabel}
                </p>

                {signingStatus === "notarized" ? (
                  <p className="mt-0.5 text-xs sm:text-sm font-medium text-[#F4F1EA]">
                    {dict.pricing.specs.signingNotarized}
                  </p>
                ) : (
                  <div>
                    <p className="mt-0.5 text-xs sm:text-sm font-medium text-[#F4F1EA]">
                      {dict.pricing.specs.signingUnsignedBadge}
                    </p>
                    <button
                      type="button"
                      onClick={() => setGatekeeperOpen((v) => !v)}
                      aria-expanded={gatekeeperOpen}
                      className="mt-1 inline-flex items-center gap-1 text-xs font-medium text-[#E7A15A] hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A] rounded"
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
                      <p className="mt-2 rounded-xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F] p-3 text-xs leading-relaxed text-[#A7A6A3]">
                        {dict.pricing.specs.signingUnsignedExplanation}
                      </p>
                    )}
                  </div>
                )}
              </div>
            </div>
          </div>

          {/* Tested Tablet Matrix */}
          <div className="mt-5 border-t border-[#F4F1EA]/[0.06] pt-5">
            <p className="text-xs font-medium text-[#A7A6A3]">
              {dict.pricing.specs.tabletsTitle}
            </p>
            <div className="mt-3 grid grid-cols-1 gap-2.5 sm:grid-cols-2">
              {tabletMatrix.map((item) => (
                <div
                  key={item.id}
                  className={cn(
                    "rounded-xl border px-3.5 py-2.5",
                    item.highlightDirectApk
                      ? "border-[#E7A15A]/30 bg-[#1A1B1F]"
                      : "border-[#F4F1EA]/[0.07] bg-[#1A1B1F]/70"
                  )}
                >
                  <p className="text-xs font-semibold text-[#F4F1EA]">
                    {dict.locale === "ar" ? item.brandAr : item.brandEn}
                  </p>
                  <p className="mt-0.5 text-[11px] text-[#A7A6A3]">
                    {dict.locale === "ar" ? item.noteAr : item.noteEn}
                  </p>
                </div>
              ))}
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
