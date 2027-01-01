"use client";

import { useRef, useState } from "react";
import {
  ArrowDown,
  Download,
  Film,
  MonitorSmartphone,
  Volume2,
  VolumeX,
} from "lucide-react";
import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { CopperButton } from "@/components/ui/CopperButton";
import { Pill } from "@/components/ui/Pill";

interface HeroProps {
  dict: SiteDictionary;
  onOpenCheckout: () => void;
}

export function Hero({ dict, onOpenCheckout }: HeroProps) {
  const [view, setView] = useState<"official_film" | "real_ui">("official_film");
  const [isMuted, setIsMuted] = useState(true);
  const [videoFailed, setVideoFailed] = useState(false);
  const videoRef = useRef<HTMLVideoElement | null>(null);

  const isAr = dict.locale === "ar";
  const videoSrc =
    view === "official_film"
      ? siteConfig.media.heroReelUrl
      : siteConfig.media.extendClipUrl;
  const posterSrc =
    view === "official_film"
      ? siteConfig.media.heroPosterUrl
      : siteConfig.media.shotDevices;

  function toggleMute() {
    const el = videoRef.current;
    if (!el) return;
    const nextMuted = !isMuted;
    el.muted = nextMuted;
    if (!nextMuted && el.paused) {
      void el.play();
    }
    if (!nextMuted && el.currentTime > 2) {
      // Restart cleanly from the hook when a user first unmutes
      el.currentTime = 0;
    }
    setIsMuted(nextMuted);
  }

  return (
    <section className="relative overflow-hidden pt-10 pb-12 sm:pt-16 sm:pb-16">
      {/* Subtle restrained ambient copper radial glow */}
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-x-0 top-0 mx-auto h-[420px] max-w-4xl bg-ambient-copper"
      />

      <div className="relative mx-auto max-w-5xl px-4 text-center sm:px-6">
        <Pill className="mb-5">{dict.hero.badge}</Pill>

        <h1 className="mx-auto max-w-3xl text-balance text-3xl font-semibold tracking-tight text-[#F4F1EA] sm:text-5xl lg:text-[3.45rem] lg:leading-[1.12]">
          <span className="block">{dict.hero.headline}</span>
          <span className="mt-1 block bg-gradient-to-r from-[#F4F1EA] via-[#F0C88C] to-[#E7A15A] bg-clip-text text-transparent">
            {dict.hero.headlineAccent}
          </span>
        </h1>

        <p className="mx-auto mt-4 max-w-2xl text-pretty text-sm leading-relaxed text-[#A7A6A3] sm:text-lg">
          {dict.hero.subheadline}
        </p>

        <div className="mt-7 flex flex-col items-center justify-center gap-3 sm:flex-row sm:gap-4">
          <CopperButton
            size="lg"
            href={siteConfig.links.macDmgUrl}
            className="w-full sm:w-auto"
          >
            <Download className="h-4 w-4" />
            <span>
              {isAr
                ? "حمّل للماك (DMG) — 60 يوم مجانًا"
                : "Download for Mac (DMG) — 60 Days Free"}
            </span>
          </CopperButton>

          <CopperButton
            href="#demo"
            variant="ghost"
            size="lg"
            className="w-full sm:w-auto"
          >
            <ArrowDown className="h-4 w-4 text-[#E7A15A]" />
            <span>{dict.hero.secondaryCta}</span>
          </CopperButton>
        </div>

        <p className="mt-4 text-xs text-[#6E6E73] sm:text-sm">
          {dict.hero.trustLine}
        </p>

        {/* Prominent 60-Day Free Open Beta pill */}
        <div className="mt-4 inline-flex flex-wrap items-center justify-center gap-2 rounded-full border border-[#34D399]/30 bg-[#34D399]/10 px-4 py-1.5 text-xs font-semibold text-[#34D399] sm:text-sm">
          <span>
            {isAr
              ? "60 يوم مجانًا في الـ Open Beta (أول 1,000 مستخدم) · بدون بطاقة بنكية · كل ميزات Pro والتحديثات"
              : "60-day Free Open Beta (first 1,000 users) · No credit card · All Pro features & updates"}
          </span>
        </div>

        {/* Official Duetoo Launch Film (Google Vids final-vid.mp4 optimized for instant web playback) */}
        <div
          id="hero-video"
          className="mx-auto mt-9 max-w-4xl overflow-hidden rounded-3xl border border-[#F4F1EA]/12 bg-[#1A1B1F] p-2 sm:p-3 shadow-card"
        >
          <div className="relative overflow-hidden rounded-2xl bg-[#101114] aspect-video">
            {!videoFailed ? (
              <video
                ref={videoRef}
                key={videoSrc}
                src={videoSrc}
                poster={posterSrc}
                autoPlay
                muted={isMuted}
                loop
                playsInline
                controls
                preload="metadata"
                onError={() => setVideoFailed(true)}
                className="h-full w-full object-cover bg-[#101114]"
              />
            ) : (
              // eslint-disable-next-line @next/next/no-img-element
              <img
                src={posterSrc}
                alt="duetoo MacBook Pro and Android tablet connected wirelessly"
                className="h-full w-full object-cover bg-[#101114]"
              />
            )}

            {/* Floating 1-Tap Sound Toggle for the official voiceover film */}
            {view === "official_film" && !videoFailed && (
              <button
                type="button"
                onClick={toggleMute}
                aria-label={isMuted ? "Unmute voiceover" : "Mute voiceover"}
                className="absolute top-3 end-3 z-10 inline-flex items-center gap-1.5 rounded-full border border-[#F4F1EA]/20 bg-[#101114]/85 px-3 py-1.5 text-xs font-medium text-[#F4F1EA] backdrop-blur-md transition-colors hover:border-[#E7A15A]/60 hover:text-[#E7A15A] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]"
              >
                {isMuted ? (
                  <>
                    <VolumeX className="h-3.5 w-3.5 text-[#E7A15A]" />
                    <span>{isAr ? "شغّل الصوت" : "Play with Sound"}</span>
                  </>
                ) : (
                  <>
                    <Volume2 className="h-3.5 w-3.5 text-[#34D399]" />
                    <span>{isAr ? "كتم الصوت" : "Mute"}</span>
                  </>
                )}
              </button>
            )}
          </div>

          <div className="mt-2.5 flex flex-wrap items-center justify-center gap-2 px-1 py-1">
            <button
              type="button"
              onClick={() => {
                setVideoFailed(false);
                setIsMuted(true);
                setView("official_film");
              }}
              aria-pressed={view === "official_film"}
              className={cn(
                "inline-flex items-center gap-1.5 rounded-xl px-3.5 py-1.5 text-xs font-medium transition-all focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]",
                view === "official_film"
                  ? "bg-[#E7A15A]/20 text-[#F4F1EA] border border-[#E7A15A]/45"
                  : "bg-[#101114]/70 text-[#A7A6A3] border border-[#F4F1EA]/[0.06] hover:text-[#F4F1EA]"
              )}
            >
              <Film className="h-3.5 w-3.5 text-[#E7A15A]" />
              <span>{isAr ? "الفيديو الرسمي (٣٧ ثانية)" : "Official Launch Film (37s)"}</span>
            </button>

            <button
              type="button"
              onClick={() => {
                setVideoFailed(false);
                setIsMuted(true);
                setView("real_ui");
              }}
              aria-pressed={view === "real_ui"}
              className={cn(
                "inline-flex items-center gap-1.5 rounded-xl px-3.5 py-1.5 text-xs font-medium transition-all focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]",
                view === "real_ui"
                  ? "bg-[#E7A15A]/20 text-[#F4F1EA] border border-[#E7A15A]/45"
                  : "bg-[#101114]/70 text-[#A7A6A3] border border-[#F4F1EA]/[0.06] hover:text-[#F4F1EA]"
              )}
            >
              <MonitorSmartphone className="h-3.5 w-3.5 text-[#E7A15A]" />
              <span>{isAr ? "جولة سريعة داخل التطبيق" : "UI Screenshots Tour"}</span>
            </button>
          </div>
        </div>

        {/* Ultra-Simple 3-Step Visual Strip */}
        <div className="mx-auto mt-6 grid max-w-4xl grid-cols-1 gap-3 text-start sm:grid-cols-3">
          {dict.hero.quickSteps.map((s) => (
            <div
              key={s.step}
              className="rounded-2xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F]/75 p-4"
            >
              <div className="flex items-center gap-2">
                <span
                  dir="ltr"
                  className="rounded-md bg-[#E7A15A]/15 px-2 py-0.5 text-[11px] font-bold text-[#E7A15A]"
                >
                  {s.step}
                </span>
                <p className="text-sm font-semibold text-[#F4F1EA]">{s.title}</p>
              </div>
              <p className="mt-1.5 text-xs leading-relaxed text-[#A7A6A3]">
                {s.detail}
              </p>
            </div>
          ))}
        </div>
      </div>
    </section>
  );
}
