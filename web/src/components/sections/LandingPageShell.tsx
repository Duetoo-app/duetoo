"use client";

import { useState } from "react";
import type { SiteDictionary } from "@/content/types";
import { cn, getDirection, isRtl } from "@/lib/utils";
import { CheckoutDrawer } from "@/components/checkout/CheckoutDrawer";
import { Footer } from "@/components/layout/Footer";
import { Navbar } from "@/components/layout/Navbar";
import { BetaAndRoadmapVote } from "@/components/sections/BetaAndRoadmapVote";
import { BeforeAfterPainSection } from "@/components/sections/BeforeAfterPainSection";
import { BrandStoryStrip } from "@/components/sections/BrandStoryStrip";
import { ComparisonTable } from "@/components/sections/ComparisonTable";
import { CoreFeatures } from "@/components/sections/CoreFeatures";
import { DeviceShowcaseSection } from "@/components/sections/DeviceShowcaseSection";
import { FAQ } from "@/components/sections/FAQ";
import { Hero } from "@/components/sections/Hero";
import { InteractiveDeskDemo } from "@/components/sections/InteractiveDeskDemo";
import { PricingAndTrust } from "@/components/sections/PricingAndTrust";

interface LandingPageShellProps {
  dict: SiteDictionary;
}

export function LandingPageShell({ dict }: LandingPageShellProps) {
  const [checkoutOpen, setCheckoutOpen] = useState(false);
  const dir = getDirection(dict.locale);
  const rtl = isRtl(dict.locale);

  return (
    <div
      dir={dir}
      lang={dict.locale}
      className={cn(
        "min-h-screen bg-[#101114] text-[#F4F1EA] selection:bg-[#E7A15A]/30 selection:text-[#F4F1EA]",
        rtl ? "font-arabic" : "font-sans"
      )}
    >
      <Navbar dict={dict} onOpenCheckout={() => setCheckoutOpen(true)} />

      <main>
        <Hero dict={dict} onOpenCheckout={() => setCheckoutOpen(true)} />
        <InteractiveDeskDemo dict={dict} />
        <BeforeAfterPainSection locale={dict.locale} />
        <CoreFeatures dict={dict} />
        <DeviceShowcaseSection locale={dict.locale} />
        <ComparisonTable dict={dict} />
        <BrandStoryStrip locale={dict.locale} />
        <PricingAndTrust
          dict={dict}
          onOpenCheckout={() => setCheckoutOpen(true)}
        />
        <BetaAndRoadmapVote dict={dict} />
        <FAQ dict={dict} />
      </main>

      <Footer dict={dict} />

      <CheckoutDrawer
        open={checkoutOpen}
        onClose={() => setCheckoutOpen(false)}
        dict={dict}
      />
    </div>
  );
}
