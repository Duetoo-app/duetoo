"use client";

import Image from "next/image";
import { useState } from "react";
import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { SectionHeader } from "@/components/ui/SectionHeader";

interface ProductGalleryProps {
  dict: SiteDictionary;
}

const SHOT_SRC_MAP = {
  devices: siteConfig.media.shotDevices,
  displays: siteConfig.media.shotDisplays,
  filedrop: siteConfig.media.shotFileDrop,
} as const;

/**
 * Replaces the earlier simulated HTML desk mockup with actual macOS Control Center
 * captures (`mac-devices`, `mac-displays`, `mac-filedrop`) in WebP via `next/image`.
 */
export function ProductGallery({ dict }: ProductGalleryProps) {
  const [activeId, setActiveId] = useState<"devices" | "displays" | "filedrop">("displays");
  const activeItem =
    dict.gallery.items.find((item) => item.id === activeId) ?? dict.gallery.items[0];

  return (
    <section id="screens" className="py-12 sm:py-16 scroll-mt-20">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <SectionHeader
          eyebrow={dict.gallery.eyebrow}
          title={dict.gallery.title}
          subtitle={dict.gallery.subtitle}
        />

        <div className="mt-8 flex flex-wrap items-center justify-center gap-2">
          {dict.gallery.items.map((item) => {
            const selected = item.id === activeId;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => setActiveId(item.id)}
                aria-pressed={selected}
                className={cn(
                  "rounded-xl px-4 py-2 text-xs sm:text-sm font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]",
                  selected
                    ? "bg-[#E7A15A] text-[#101114] font-semibold"
                    : "border border-[#F4F1EA]/12 bg-[#1A1B1F] text-[#A7A6A3] hover:text-[#F4F1EA]"
                )}
              >
                {item.label}
              </button>
            );
          })}
        </div>

        <div className="mt-6 overflow-hidden rounded-3xl border border-[#F4F1EA]/[0.09] bg-[#1A1B1F] p-2.5 sm:p-4 shadow-card">
          <div className="relative aspect-[1215/798] w-full overflow-hidden rounded-2xl bg-[#101114]">
            <Image
              key={activeItem.id}
              src={SHOT_SRC_MAP[activeItem.id]}
              alt={activeItem.alt}
              width={1215}
              height={798}
              sizes="(max-width: 768px) 100vw, 1088px"
              className="h-full w-full object-contain bg-[#101114]"
            />
          </div>
          <div className="mt-3 flex flex-col justify-between gap-2 px-1.5 sm:flex-row sm:items-center">
            <p className="text-xs sm:text-sm text-[#A7A6A3]">{activeItem.caption}</p>
            {/* TODO: Replace with a real short screen recording showing drag-to-tablet flow */}
            <span className="text-[11px] text-[#9A9AA1]">
              {dict.gallery.recordingTodoLabel}
            </span>
          </div>
        </div>
      </div>
    </section>
  );
}
