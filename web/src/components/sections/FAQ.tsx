"use client";

import { useState } from "react";
import { ChevronDown } from "lucide-react";
import type { SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { SectionHeader } from "@/components/ui/SectionHeader";
import { BilingualText } from "@/components/ui/PriceTag";

interface FAQProps {
  dict: SiteDictionary;
}

export function FAQ({ dict }: FAQProps) {
  const [openIndex, setOpenIndex] = useState<number | null>(0);

  return (
    <section id="faq" className="py-14 sm:py-20 scroll-mt-20">
      <div className="mx-auto max-w-3xl px-4 sm:px-6">
        <SectionHeader
          eyebrow={dict.faq.eyebrow}
          title={dict.faq.title}
          subtitle={dict.faq.subtitle}
        />

        <div className="mt-10 divide-y divide-cream/10 rounded-3xl border border-cream/10 bg-elevated">
          {dict.faq.items.map((item, index) => {
            const open = openIndex === index;
            return (
              <div key={item.question}>
                <button
                  type="button"
                  aria-expanded={open}
                  onClick={() => setOpenIndex(open ? null : index)}
                  className="flex w-full items-center justify-between gap-4 px-5 py-4 text-start sm:px-6 sm:py-5 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-cta"
                >
                  <span className="text-sm font-semibold text-cream sm:text-base">
                    {item.question}
                  </span>
                  <ChevronDown
                    className={cn(
                      "h-4 w-4 shrink-0 text-muted transition-transform",
                      open && "rotate-180 text-cta"
                    )}
                  />
                </button>
                {open && (
                  <div className="body-copy px-5 pb-5 text-sm leading-relaxed text-muted sm:px-6">
                    <BilingualText text={item.answer} />
                  </div>
                )}
              </div>
            );
          })}
        </div>
      </div>
    </section>
  );
}
