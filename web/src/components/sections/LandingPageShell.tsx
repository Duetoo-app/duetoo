"use client";

import { useState } from "react";
import { contentFlags } from "@/config/theme";
import type { PlanId } from "@/config/site";
import type { SiteDictionary } from "@/content/types";
import { cn, getDirection, isRtl } from "@/lib/utils";
import { CheckoutDrawer } from "@/components/checkout/CheckoutDrawer";
import { Footer } from "@/components/layout/Footer";
import { Navbar } from "@/components/layout/Navbar";
import { BetaAndRoadmapVote } from "@/components/sections/BetaAndRoadmapVote";
import { ComparisonTable } from "@/components/sections/ComparisonTable";
import { CoreFeatures } from "@/components/sections/CoreFeatures";
import { FAQ } from "@/components/sections/FAQ";
import { Hero } from "@/components/sections/Hero";
import { MakerAndProof } from "@/components/sections/MakerAndProof";
import { PricingAndTrust } from "@/components/sections/PricingAndTrust";
import { ProductGallery } from "@/components/sections/ProductGallery";

interface LandingPageShellProps {
  dict: SiteDictionary;
}

/**
 * Section order (spec):
 * Hero → Features → Screenshots → Comparison → Pricing → FAQ
 * → closing CTA → vote (demoted) → footer
 */
export function LandingPageShell({ dict }: LandingPageShellProps) {
  const [checkoutOpen, setCheckoutOpen] = useState(false);
  const [selectedPlan, setSelectedPlan] = useState<PlanId>("pro");
  const dir = getDirection(dict.locale);
  const rtl = isRtl(dict.locale);

  function openPlanCheckout(planId: PlanId) {
    setSelectedPlan(planId);
    setCheckoutOpen(true);
  }

  return (
    <div
      dir={dir}
      lang={dict.locale}
      className={cn(
        "min-h-screen bg-bg text-cream selection:bg-cta/30 selection:text-cream",
        rtl ? "font-arabic" : "font-sans"
      )}
    >
      <Navbar dict={dict} />

      <main>
        <Hero dict={dict} />
        <CoreFeatures dict={dict} />
        <ProductGallery dict={dict} />
        <ComparisonTable dict={dict} />
        <PricingAndTrust dict={dict} onOpenCheckout={openPlanCheckout} />
        {contentFlags.showMakerAndProof && <MakerAndProof dict={dict} />}
        <FAQ dict={dict} />
        <BetaAndRoadmapVote dict={dict} mode="closing" />
        <BetaAndRoadmapVote dict={dict} mode="vote" />
      </main>

      <Footer dict={dict} />

      <CheckoutDrawer
        open={checkoutOpen}
        planId={selectedPlan}
        onClose={() => setCheckoutOpen(false)}
        dict={dict}
      />
    </div>
  );
}
