"use client";

import type { Locale } from "@/lib/utils";
import { isRtl } from "@/lib/utils";

interface BrandStoryStripProps {
  locale: Locale;
}

export function BrandStoryStrip({ locale }: BrandStoryStripProps) {
  const rtl = isRtl(locale);

  return (
    <section className="border-t border-white/[0.06] py-16 sm:py-20">
      <div className="mx-auto max-w-3xl px-4 text-center sm:px-6">
        <p className="font-mono text-xs uppercase tracking-[0.22em] text-[#E7A15A]">
          du · et · oo
        </p>
        <h2 className="mt-3 text-2xl font-bold text-[#F4F1EA] sm:text-3xl">
          {rtl
            ? "«دويتو» — جهازين من عالمين مختلفين، أخيرًا بيعزفوا سوا."
            : "“Duetoo” — two devices from different worlds, finally in sync."}
        </h2>
        <p className="mt-4 text-sm leading-relaxed text-[#A8A59C] sm:text-base">
          {rtl
            ? "مش لازم تشتري كل أجهزتك من نفس الشركة علشان يشتغلوا مع بعض بسلاسة. Duetoo اتبنى علشان يجمع الماك وتابلت أو موبايل الأندرويد في تجربة محلية واحدة، سريعة، ومقفولة على أجهزتك بس."
            : "You shouldn’t have to buy every screen from one vendor just to get a seamless workspace. Duetoo brings macOS and Android together locally — fast, private, and yours to keep."}
        </p>
      </div>
    </section>
  );
}
