"use client";

import { useState } from "react";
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
        "min-h-screen bg-[#101114] text-[#F4F1EA] selection:bg-[#E7A15A]/30 selection:text-[#F4F1EA]",
        rtl ? "font-arabic" : "font-sans"
      )}
    >
      <Navbar dict={dict} />

      <main>
        <Hero dict={dict} onOpenCheckout={openPlanCheckout} />
        <ProductGallery dict={dict} />
        <CoreFeatures dict={dict} />
        <ComparisonTable dict={dict} />
        <PricingAndTrust dict={dict} onOpenCheckout={openPlanCheckout} />
        <MakerAndProof dict={dict} />
        <BetaAndRoadmapVote dict={dict} />
        <FAQ dict={dict} />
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
