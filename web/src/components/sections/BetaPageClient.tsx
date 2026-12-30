"use client";

import { useState, type FormEvent } from "react";
import Link from "next/link";
import {
  ArrowLeft,
  ArrowRight,
  ArrowUpRight,
  CheckCircle2,
  Download,
  Laptop,
  Play,
  Sparkles,
  Tablet,
} from "lucide-react";
import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "@/content/types";
import { cn, getDirection, isRtl } from "@/lib/utils";
import { CheckoutDrawer } from "@/components/checkout/CheckoutDrawer";
import { Footer } from "@/components/layout/Footer";
import { Navbar } from "@/components/layout/Navbar";
import { CopperButton } from "@/components/ui/CopperButton";
import { Pill } from "@/components/ui/Pill";

interface BetaPageClientProps {
  dict: SiteDictionary;
}

export function BetaPageClient({ dict }: BetaPageClientProps) {
  const [checkoutOpen, setCheckoutOpen] = useState(false);
  const [email, setEmail] = useState("");
  const [tabletBrand, setTabletBrand] = useState(
    dict.checkout.waitlist.tabletOptions[0]?.value ?? "huawei_matepad"
  );
  const [status, setStatus] = useState<"idle" | "submitting" | "success" | "error">("idle");

  const rtl = isRtl(dict.locale);
  const dir = getDirection(dict.locale);
  const switchLangHref = dict.locale === "ar" ? "/beta?lang=en" : "/beta?lang=ar";
  const BackArrow = rtl ? ArrowRight : ArrowLeft;

  const { macDmgUrl, androidApkUrl, playBetaUrl } = siteConfig.links;

  async function handleBetaRequest(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setStatus("submitting");
    try {
      const res = await fetch("/api/waitlist", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email,
          tabletBrand,
          locale: dict.locale,
          source: "closed_beta_14d",
        }),
      });
      if (!res.ok) throw new Error("Invalid");
      setStatus("success");
    } catch {
      setStatus("error");
    }
  }

  const channels = [
    {
      id: "mac",
      icon: Laptop,
      url: macDmgUrl,
      copy: dict.betaPage.channels.macDmg,
    },
    {
      id: "apk",
      icon: Tablet,
      url: androidApkUrl,
      copy: dict.betaPage.channels.huaweiApk,
    },
    {
      id: "play",
      icon: Play,
      url: playBetaUrl,
      copy: dict.betaPage.channels.googlePlay,
    },
  ];

  return (
    <div
      dir={dir}
      lang={dict.locale}
      className={cn(
        "min-h-screen bg-[#101114] text-[#F4F1EA]",
        rtl ? "font-arabic" : "font-sans"
      )}
    >
      <Navbar
        dict={dict}
        basePath={`/${dict.locale}`}
        switchHrefOverride={switchLangHref}
        onOpenCheckout={() => setCheckoutOpen(true)}
      />

      <main className="mx-auto max-w-5xl px-4 py-12 sm:px-6 sm:py-16">
        <Link
          href={`/${dict.locale}`}
          className="inline-flex items-center gap-2 text-xs font-medium text-[#A7A6A3] transition-colors hover:text-[#F4F1EA]"
        >
          <BackArrow className="h-3.5 w-3.5" />
          <span>{dict.betaPage.backHome}</span>
        </Link>

        <div className="mt-6">
          <Pill className="mb-4">{dict.betaPage.eyebrow}</Pill>
          <h1 className="text-balance text-3xl font-semibold tracking-tight text-[#F4F1EA] sm:text-4xl">
            {dict.betaPage.title}
          </h1>
          <p className="mt-3 max-w-2xl text-sm leading-relaxed text-[#A7A6A3] sm:text-base">
            {dict.betaPage.subtitle}
          </p>
        </div>

        {/* 1. Download Channels (DMG / Direct APK / Google Play Closed Testing) */}
        <section className="mt-12">
          <h2 className="text-lg font-semibold text-[#F4F1EA]">
            {dict.betaPage.channelsTitle}
          </h2>
          <div className="mt-4 grid grid-cols-1 gap-4 md:grid-cols-3">
            {channels.map((ch) => {
              const Icon = ch.icon;
              return (
                <div
                  key={ch.id}
                  className="flex flex-col justify-between rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F] p-6"
                >
                  <div>
                    <div className="flex h-10 w-10 items-center justify-center rounded-2xl border border-[#F4F1EA]/10 bg-[#101114] text-[#E7A15A]">
                      <Icon className="h-5 w-5" />
                    </div>
                    <p className="mt-4 text-xs font-medium text-[#E7A15A]">
                      {ch.copy.badge}
                    </p>
                    <h3 className="mt-1 text-base font-semibold text-[#F4F1EA]">
                      {ch.copy.title}
                    </h3>
                    <p className="mt-2 text-xs leading-relaxed text-[#A7A6A3]">
                      {ch.copy.description}
                    </p>
                  </div>

                  <div className="mt-6">
                    {ch.url ? (
                      <CopperButton href={ch.url} external size="sm" fullWidth>
                        <Download className="h-3.5 w-3.5" />
                        <span>{ch.copy.ctaReady}</span>
                        <ArrowUpRight className="h-3.5 w-3.5" />
                      </CopperButton>
                    ) : (
                      <CopperButton
                        href="#join-beta"
                        variant="ghost"
                        size="sm"
                        fullWidth
                      >
                        <span>{ch.copy.ctaPending}</span>
                      </CopperButton>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        </section>

        {/* 2. Setup Guide Steps */}
        <section className="mt-12">
          <h2 className="text-lg font-semibold text-[#F4F1EA]">
            {dict.betaPage.stepsTitle}
          </h2>
          <div className="mt-4 grid grid-cols-1 gap-4 md:grid-cols-3">
            {dict.betaPage.steps.map((step, index) => (
              <div
                key={step.title}
                className="rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F]/80 p-6"
              >
                <span className="inline-flex h-7 w-7 items-center justify-center rounded-full bg-[#E7A15A]/15 text-xs font-bold text-[#E7A15A]">
                  {index + 1}
                </span>
                <h3 className="mt-3 text-sm font-semibold text-[#F4F1EA]">
                  {step.title}
                </h3>
                <p className="mt-2 text-xs leading-relaxed text-[#A7A6A3]">
                  {step.body}
                </p>
              </div>
            ))}
          </div>
        </section>

        {/* 3. Beta Invite & Founder Discount Registration Form */}
        <section
          id="join-beta"
          className="mt-12 scroll-mt-24 rounded-3xl border border-[#E7A15A]/30 bg-[#1A1B1F] p-6 sm:p-8"
        >
          <h2 className="text-xl font-semibold text-[#F4F1EA]">
            {dict.betaPage.joinCardTitle}
          </h2>
          <p className="mt-2 max-w-2xl text-sm text-[#A7A6A3]">
            {dict.betaPage.joinCardSubtitle}
          </p>

          {status === "success" ? (
            <div className="mt-6 flex items-start gap-3 rounded-2xl border border-[#E7A15A]/30 bg-[#101114] p-5">
              <CheckCircle2 className="mt-0.5 h-5 w-5 shrink-0 text-[#E7A15A]" />
              <div>
                <p className="text-sm font-semibold text-[#F4F1EA]">
                  {dict.checkout.waitlist.successTitle}
                </p>
                <p className="mt-1 text-xs leading-relaxed text-[#A7A6A3]">
                  {dict.checkout.waitlist.successBody}
                </p>
              </div>
            </div>
          ) : (
            <form
              onSubmit={handleBetaRequest}
              className="mt-6 grid grid-cols-1 gap-4 sm:grid-cols-[1.2fr_1.2fr_auto] sm:items-end"
            >
              <div>
                <label
                  htmlFor="beta-email"
                  className="block text-xs font-medium text-[#F4F1EA]"
                >
                  {dict.checkout.waitlist.emailLabel}
                </label>
                <input
                  id="beta-email"
                  type="email"
                  required
                  dir="ltr"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  placeholder={dict.checkout.waitlist.emailPlaceholder}
                  className="mt-1.5 w-full rounded-xl border border-[#F4F1EA]/12 bg-[#101114] px-3.5 py-2.5 text-sm text-[#F4F1EA] placeholder:text-[#6E6E73] focus:border-[#E7A15A] focus:outline-none focus:ring-1 focus:ring-[#E7A15A]"
                />
              </div>

              <div>
                <label
                  htmlFor="beta-tablet"
                  className="block text-xs font-medium text-[#F4F1EA]"
                >
                  {dict.checkout.waitlist.tabletLabel}
                </label>
                <select
                  id="beta-tablet"
                  value={tabletBrand}
                  onChange={(e) => setTabletBrand(e.target.value)}
                  className="mt-1.5 w-full rounded-xl border border-[#F4F1EA]/12 bg-[#101114] px-3.5 py-2.5 text-sm text-[#F4F1EA] focus:border-[#E7A15A] focus:outline-none focus:ring-1 focus:ring-[#E7A15A]"
                >
                  {dict.checkout.waitlist.tabletOptions.map((opt) => (
                    <option key={opt.value} value={opt.value}>
                      {opt.label}
                    </option>
                  ))}
                </select>
              </div>

              <CopperButton
                type="submit"
                size="md"
                disabled={status === "submitting"}
              >
                <Sparkles className="h-4 w-4" />
                <span>
                  {status === "submitting"
                    ? dict.checkout.waitlist.submittingButton
                    : dict.checkout.waitlist.submitButton}
                </span>
              </CopperButton>
            </form>
          )}

          {status === "error" && (
            <p className="mt-3 text-xs text-amber-400" role="alert">
              {dict.checkout.waitlist.errorGeneric}
            </p>
          )}
        </section>
      </main>

      <Footer dict={dict} basePath={`/${dict.locale}`} />

      <CheckoutDrawer
        open={checkoutOpen}
        onClose={() => setCheckoutOpen(false)}
        dict={dict}
      />
    </div>
  );
}
