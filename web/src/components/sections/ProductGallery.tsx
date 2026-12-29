"use client";

import Image from "next/image";
import { useState } from "react";
import { contentFlags } from "@/config/theme";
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

export function ProductGallery({ dict }: ProductGalleryProps) {
  // Default to connected Devices view (not Waiting / Displays-first)
  const [activeId, setActiveId] = useState<"devices" | "displays" | "filedrop">(
    "devices"
  );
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
                  "rounded-full px-4 py-2 text-body-min sm:text-sm font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cta",
                  selected
                    ? "bg-cta text-cta-text font-semibold"
                    : "border border-cream/15 bg-surface text-muted hover:text-cream"
                )}
              >
                {item.label}
              </button>
            );
          })}
        </div>

        <div className="mt-6 overflow-hidden rounded-3xl border border-cream/10 bg-elevated p-2.5 sm:p-4 shadow-card">
          <div className="relative aspect-[1215/798] w-full overflow-hidden rounded-2xl bg-bg">
            <Image
              key={activeItem.id}
              src={SHOT_SRC_MAP[activeItem.id]}
              alt={activeItem.alt}
              width={1215}
              height={798}
              sizes="(max-width: 768px) 100vw, 1088px"
              className="h-full w-full object-contain bg-bg"
            />
          </div>
          <div className="mt-3 flex flex-col justify-between gap-2 px-1.5 sm:flex-row sm:items-center">
            <p className="text-body-min sm:text-sm text-muted">{activeItem.caption}</p>
            {contentFlags.showGalleryRecordingTodo &&
              dict.gallery.recordingTodoLabel && (
                <span className="text-body-min text-muted">
                  {dict.gallery.recordingTodoLabel}
                </span>
              )}
          </div>
        </div>
      </div>
    </section>
  );
}
