"use client";

import { useEffect, useState, type FormEvent } from "react";
import Link from "next/link";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  ArrowUpRight,
  Check,
  CheckCircle2,
  Copy,
  CreditCard,
  MessageCircle,
  ShieldCheck,
  Sparkles,
  Wallet,
  X,
} from "lucide-react";
import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "@/content/types";
import { buildWhatsAppUrl, getDirection } from "@/lib/utils";
import { CopperButton } from "@/components/ui/CopperButton";
import { Pill } from "@/components/ui/Pill";

interface CheckoutDrawerProps {
  open: boolean;
  onClose: () => void;
  dict: SiteDictionary;
}

export function CheckoutDrawer({ open, onClose, dict }: CheckoutDrawerProps) {
  const prefersReducedMotion = useReducedMotion();
  const dir = getDirection(dict.locale);
  const mode = siteConfig.checkoutMode;

  const [email, setEmail] = useState("");
  const [tabletBrand, setTabletBrand] = useState(
    dict.checkout.waitlist.tabletOptions[0]?.value ?? "huawei_matepad"
  );
  const [status, setStatus] = useState<"idle" | "submitting" | "success" | "error">("idle");
  const [errorMsg, setErrorMsg] = useState("");
  const [copiedInstapay, setCopiedInstapay] = useState(false);

  useEffect(() => {
    if (!open) return;
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        onClose();
      }
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [open, onClose]);

  async function handleWaitlistSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setStatus("submitting");
    setErrorMsg("");

    try {
      const response = await fetch("/api/waitlist", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email,
          tabletBrand,
          locale: dict.locale,
          source: "founder_checkout_drawer",
        }),
      });

      if (!response.ok) {
        throw new Error("Invalid submission");
      }
      setStatus("success");
    } catch {
      setStatus("error");
      setErrorMsg(dict.checkout.waitlist.errorGeneric);
    }
  }

  async function handleCopyInstapay() {
    if (!siteConfig.links.instapayAddress) return;
    try {
      await navigator.clipboard.writeText(siteConfig.links.instapayAddress);
      setCopiedInstapay(true);
      window.setTimeout(() => setCopiedInstapay(false), 2200);
    } catch {
      setCopiedInstapay(false);
    }
  }

  const manualWhatsAppLink = buildWhatsAppUrl(
    siteConfig.links.whatsappDigits,
    dict.checkout.manual.whatsappPrefill
  );

  const manualMailtoLink = siteConfig.links.supportEmail
    ? `mailto:${siteConfig.links.supportEmail}?subject=${encodeURIComponent(
        "duetoo Pro Founder License Receipt"
      )}&body=${encodeURIComponent(dict.checkout.manual.whatsappPrefill)}`
    : "";

  const { checkoutUrl, instapayAddress, instapayUrl, paypalUrl } = siteConfig.links;
  const { founderPriceEgp } = siteConfig.pricing;

  return (
    <AnimatePresence>
      {open && (
        <div
          dir={dir}
          className="fixed inset-0 z-50 flex items-end justify-center sm:items-center p-0 sm:p-4"
          role="dialog"
          aria-modal="true"
          aria-labelledby="checkout-drawer-title"
        >
          {/* Backdrop */}
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: prefersReducedMotion ? 0 : 0.18 }}
            onClick={onClose}
            className="fixed inset-0 bg-black/75 backdrop-blur-sm"
          />

          {/* Panel */}
          <motion.div
            initial={prefersReducedMotion ? { opacity: 0 } : { opacity: 0, y: 24 }}
            animate={{ opacity: 1, y: 0 }}
            exit={prefersReducedMotion ? { opacity: 0 } : { opacity: 0, y: 18 }}
            transition={{ duration: prefersReducedMotion ? 0 : 0.22, ease: "easeOut" }}
            className="relative z-10 max-h-[92vh] overflow-y-auto w-full max-w-lg rounded-t-3xl sm:rounded-3xl border border-[#F4F1EA]/12 bg-[#1A1B1F] p-6 sm:p-7 shadow-card"
          >
            <div className="flex items-start justify-between gap-4">
              <Pill>{dict.checkout.offerSummary}</Pill>
              <button
                type="button"
                onClick={onClose}
                aria-label={dict.checkout.closeLabel}
                className="inline-flex h-8 w-8 items-center justify-center rounded-xl border border-[#F4F1EA]/10 bg-[#101114]/60 text-[#A7A6A3] transition-colors hover:text-[#F4F1EA] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]"
              >
                <X className="h-4 w-4" />
              </button>
            </div>

            {/* MODE 1: WAITLIST */}
            {mode === "waitlist" && (
              <div className="mt-5">
                <h3
                  id="checkout-drawer-title"
                  className="text-xl font-semibold text-[#F4F1EA]"
                >
                  {dict.checkout.waitlist.title}
                </h3>
                <p className="mt-2 text-sm leading-relaxed text-[#A7A6A3]">
                  {dict.checkout.waitlist.subtitle}
                </p>

                {status === "success" ? (
                  <div className="mt-6 rounded-2xl border border-[#E7A15A]/30 bg-[#101114]/80 p-5">
                    <div className="flex items-center gap-2.5 text-[#E7A15A]">
                      <CheckCircle2 className="h-5 w-5 shrink-0" />
                      <span className="font-semibold text-[#F4F1EA]">
                        {dict.checkout.waitlist.successTitle}
                      </span>
                    </div>
                    <p className="mt-2 text-sm leading-relaxed text-[#A7A6A3]">
                      {dict.checkout.waitlist.successBody}
                    </p>
                    <div className="mt-4">
                      <Link
                        href={`/beta?lang=${dict.locale}`}
                        onClick={onClose}
                        className="inline-flex items-center gap-1.5 text-xs font-semibold text-[#E7A15A] hover:underline"
                      >
                        <span>{dict.betaAndVote.beta.cta}</span>
                        <ArrowUpRight className="h-3.5 w-3.5" />
                      </Link>
                    </div>
                  </div>
                ) : (
                  <form onSubmit={handleWaitlistSubmit} className="mt-5 space-y-4">
                    <div>
                      <label
                        htmlFor="founder-email"
                        className="block text-xs font-medium text-[#F4F1EA]"
                      >
                        {dict.checkout.waitlist.emailLabel}
                      </label>
                      <input
                        id="founder-email"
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
                        htmlFor="founder-tablet"
                        className="block text-xs font-medium text-[#F4F1EA]"
                      >
                        {dict.checkout.waitlist.tabletLabel}
                      </label>
                      <select
                        id="founder-tablet"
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

                    {status === "error" && (
                      <p className="text-xs text-amber-400" role="alert">
                        {errorMsg}
                      </p>
                    )}

                    <CopperButton
                      type="submit"
                      fullWidth
                      size="lg"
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
              </div>
            )}

            {/* MODE 2: PERSONAL / P2P MULTI-COUNTRY CHECKOUT (Card/STC Pay, InstaPay, PayPal, WhatsApp) */}
            {mode === "manual" && (
              <div className="mt-5">
                <h3
                  id="checkout-drawer-title"
                  className="text-xl font-semibold text-[#F4F1EA]"
                >
                  {dict.checkout.manual.title}
                </h3>
                <p className="mt-1.5 text-sm text-[#A7A6A3]">
                  {dict.checkout.manual.subtitle}
                </p>

                <div className="mt-5 space-y-3.5">
                  {/* Step 1: Available personal payment channels */}
                  <div className="rounded-2xl border border-[#F4F1EA]/10 bg-[#101114]/80 p-4 space-y-3">
                    <p className="text-sm font-semibold text-[#F4F1EA]">
                      {dict.checkout.manual.methodsLabel}
                    </p>

                    {/* Channel A: Card / Apple Pay / STC Pay Visa link */}
                    {checkoutUrl && (
                      <div>
                        <CopperButton
                          href={checkoutUrl}
                          external
                          size="sm"
                          fullWidth
                        >
                          <CreditCard className="h-4 w-4" />
                          <span>{dict.checkout.manual.cardCta}</span>
                          <ArrowUpRight className="h-3.5 w-3.5" />
                        </CopperButton>
                        <p className="mt-1 text-[11px] text-[#6E6E73]">
                          {dict.checkout.manual.cardSubnote}
                        </p>
                      </div>
                    )}

                    {/* Channel B: InstaPay Instant Transfer (Egypt) */}
                    {(instapayAddress || instapayUrl) && (
                      <div className="rounded-xl border border-[#E7A15A]/25 bg-[#1A1B1F] p-3">
                        <div className="flex items-center justify-between gap-2">
                          <span className="inline-flex items-center gap-1.5 text-xs font-semibold text-[#F4F1EA]">
                            <Wallet className="h-3.5 w-3.5 text-[#E7A15A]" />
                            <span>{dict.checkout.manual.instapayTitle}</span>
                          </span>
                          {founderPriceEgp && (
                            <span
                              dir="ltr"
                              className="rounded-md bg-[#E7A15A]/15 px-2 py-0.5 text-[11px] font-semibold text-[#E7A15A]"
                            >
                              {founderPriceEgp}
                            </span>
                          )}
                        </div>

                        {instapayAddress && (
                          <div className="mt-2 flex items-center justify-between gap-2 rounded-lg border border-[#F4F1EA]/10 bg-[#101114] px-3 py-2">
                            <code
                              dir="ltr"
                              className="truncate text-xs font-medium text-[#F4F1EA]"
                            >
                              {instapayAddress}
                            </code>
                            <button
                              type="button"
                              onClick={handleCopyInstapay}
                              className="inline-flex shrink-0 items-center gap-1 rounded-lg bg-[#E7A15A]/20 px-2.5 py-1 text-[11px] font-semibold text-[#E7A15A] hover:bg-[#E7A15A]/30"
                            >
                              {copiedInstapay ? (
                                <Check className="h-3 w-3" />
                              ) : (
                                <Copy className="h-3 w-3" />
                              )}
                              <span>
                                {copiedInstapay
                                  ? dict.checkout.manual.instapayCopied
                                  : dict.checkout.manual.instapayCopy}
                              </span>
                            </button>
                          </div>
                        )}

                        {instapayUrl && (
                          <div className="mt-2">
                            <CopperButton
                              href={instapayUrl}
                              external
                              variant="ghost"
                              size="sm"
                              fullWidth
                            >
                              <span>{dict.checkout.manual.instapayOpenApp}</span>
                              <ArrowUpRight className="h-3.5 w-3.5" />
                            </CopperButton>
                          </div>
                        )}
                      </div>
                    )}

                    {/* Channel C: Personal PayPal.me link */}
                    {paypalUrl && (
                      <CopperButton
                        href={paypalUrl}
                        external
                        variant="ghost"
                        size="sm"
                        fullWidth
                      >
                        <span>{dict.checkout.manual.paypalCta}</span>
                        <ArrowUpRight className="h-3.5 w-3.5" />
                      </CopperButton>
                    )}

                    <p className="text-[11px] leading-relaxed text-[#A7A6A3]">
                      {dict.checkout.manual.directTransferNote}
                    </p>
                  </div>

                  {/* Step 2: Send receipt via WhatsApp (or email fallback) */}
                  <div className="rounded-2xl border border-[#F4F1EA]/10 bg-[#101114]/80 p-4">
                    <p className="text-sm font-semibold text-[#F4F1EA]">
                      {dict.checkout.manual.step2Title}
                    </p>
                    <p className="mt-1 text-xs leading-relaxed text-[#A7A6A3]">
                      {dict.checkout.manual.step2Body}
                    </p>
                    {(manualWhatsAppLink || manualMailtoLink) && (
                      <div className="mt-3 flex flex-col gap-2 sm:flex-row">
                        {manualWhatsAppLink && (
                          <CopperButton
                            href={manualWhatsAppLink}
                            external
                            variant={checkoutUrl ? "ghost" : "primary"}
                            size="sm"
                            fullWidth
                          >
                            <MessageCircle className="h-4 w-4" />
                            <span>{dict.checkout.manual.step2WhatsappCta}</span>
                          </CopperButton>
                        )}
                        {!manualWhatsAppLink && manualMailtoLink && (
                          <CopperButton
                            href={manualMailtoLink}
                            external
                            variant="ghost"
                            size="sm"
                            fullWidth
                          >
                            <span>{dict.checkout.manual.step2EmailFallback}</span>
                          </CopperButton>
                        )}
                      </div>
                    )}
                  </div>

                  {/* Step 3: Receive hardware-bound personal Mac License Key */}
                  <div className="rounded-2xl border border-[#F4F1EA]/10 bg-[#101114]/80 p-4">
                    <p className="text-sm font-semibold text-[#F4F1EA]">
                      {dict.checkout.manual.step3Title}
                    </p>
                    <p className="mt-1 text-xs leading-relaxed text-[#A7A6A3]">
                      {dict.checkout.manual.step3Body}
                    </p>
                  </div>
                </div>

                <p className="mt-4 flex items-center gap-2 text-xs text-[#6E6E73]">
                  <ShieldCheck className="h-4 w-4 shrink-0 text-[#E7A15A]" />
                  <span>{dict.checkout.manual.noAccountNote}</span>
                </p>
              </div>
            )}

            {/* MODE 3: MERCHANT OF RECORD (Lemon Squeezy / Gumroad / Paddle) */}
            {mode === "mor" && (
              <div className="mt-5">
                <h3
                  id="checkout-drawer-title"
                  className="text-xl font-semibold text-[#F4F1EA]"
                >
                  {dict.checkout.mor.title}
                </h3>
                <p className="mt-2 text-sm leading-relaxed text-[#A7A6A3]">
                  {dict.checkout.mor.subtitle}
                </p>

                {checkoutUrl && (
                  <div className="mt-6">
                    <CopperButton
                      href={checkoutUrl}
                      external
                      size="lg"
                      fullWidth
                    >
                      <CreditCard className="h-4 w-4" />
                      <span>{dict.checkout.mor.cta}</span>
                      <ArrowUpRight className="h-4 w-4" />
                    </CopperButton>
                  </div>
                )}

                <div className="mt-4 space-y-1.5 rounded-2xl border border-[#F4F1EA]/10 bg-[#101114]/70 p-4 text-xs text-[#A7A6A3]">
                  <p className="font-medium text-[#F4F1EA]">
                    {dict.checkout.mor.instantDeliveryNote}
                  </p>
                  <p className="flex items-center gap-1.5 text-[#A7A6A3]">
                    <ShieldCheck className="h-3.5 w-3.5 shrink-0 text-[#E7A15A]" />
                    <span>{dict.checkout.mor.refundReminder}</span>
                  </p>
                </div>
              </div>
            )}
          </motion.div>
        </div>
      )}
    </AnimatePresence>
  );
}
