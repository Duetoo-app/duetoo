"use client";

import { useState } from "react";
import { ChevronDown } from "lucide-react";
import type { SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { BilingualText } from "@/components/ui/PriceTag";
import { SectionHeader } from "@/components/ui/SectionHeader";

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

        <div className="mt-10 divide-y divide-[#F4F1EA]/[0.08] rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F]">
          {dict.faq.items.map((item, idx) => {
            const isOpen = openIndex === idx;
            return (
              <div key={item.question} className="p-5 sm:p-6">
                <button
                  type="button"
                  onClick={() => setOpenIndex(isOpen ? null : idx)}
                  aria-expanded={isOpen}
                  className="flex w-full items-center justify-between gap-4 text-start focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A] rounded-lg"
                >
                  <span className="text-sm font-semibold text-[#F4F1EA] sm:text-base">
                    {item.question}
                  </span>
                  <ChevronDown
                    className={cn(
                      "h-4 w-4 shrink-0 text-[#A7A6A3] transition-transform duration-200",
                      isOpen && "rotate-180 text-[#E7A15A]"
                    )}
                  />
                </button>

                {isOpen && (
                  <p className="mt-3 text-sm leading-relaxed text-[#A7A6A3]">
                    <BilingualText text={item.answer} />
                  </p>
                )}
              </div>
            );
          })}
        </div>
      </div>
    </section>
  );
}
