"use client";

import { useState, type FormEvent } from "react";
import { ArrowUpRight, Check, CheckCircle2, FlaskConical, Vote } from "lucide-react";
import type { RoadmapPlatformId, SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { CopperButton } from "@/components/ui/CopperButton";
import { Pill } from "@/components/ui/Pill";

interface BetaAndRoadmapVoteProps {
  dict: SiteDictionary;
}

const PLATFORM_OPTIONS: RoadmapPlatformId[] = ["windows_host", "ipados_guest"];

export function BetaAndRoadmapVote({ dict }: BetaAndRoadmapVoteProps) {
  const [selectedPlatform, setSelectedPlatform] =
    useState<RoadmapPlatformId>("windows_host");
  const [email, setEmail] = useState("");
  const [voteState, setVoteState] = useState<
    "idle" | "submitting" | "submitted"
  >("idle");

  async function handleVoteSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setVoteState("submitting");
    try {
      await fetch("/api/roadmap-vote", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          platform: selectedPlatform,
          email: email.trim() || undefined,
          locale: dict.locale,
        }),
      });
      setVoteState("submitted");
    } catch {
      setVoteState("submitted");
    }
  }

  return (
    <section id="beta" className="py-14 sm:py-20 scroll-mt-20">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
          {/* Card 1: 14-Day Closed Beta Invite */}
          <div className="flex flex-col justify-between rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F] p-6 sm:p-8">
            <div>
              <div className="flex items-center justify-between gap-3">
                <Pill>{dict.betaAndVote.beta.eyebrow}</Pill>
                <FlaskConical className="h-5 w-5 text-[#E7A15A]" />
              </div>

              <h3 className="mt-5 text-xl font-semibold text-[#F4F1EA] sm:text-2xl">
                {dict.betaAndVote.beta.title}
              </h3>
              <p className="mt-2.5 text-sm leading-relaxed text-[#A7A6A3]">
                {dict.betaAndVote.beta.description}
              </p>

              <ul className="mt-5 space-y-2.5">
                {dict.betaAndVote.beta.perks.map((perk) => (
                  <li
                    key={perk}
                    className="flex items-start gap-2.5 text-xs sm:text-sm text-[#F4F1EA]/90"
                  >
                    <Check className="mt-0.5 h-4 w-4 shrink-0 text-[#E7A15A]" />
                    <span>{perk}</span>
                  </li>
                ))}
              </ul>
            </div>

            <div className="mt-7">
              <CopperButton
                href={`/beta?lang=${dict.locale}`}
                variant="ghost"
                fullWidth
              >
                <span>{dict.betaAndVote.beta.cta}</span>
                <ArrowUpRight className="h-4 w-4 text-[#E7A15A]" />
              </CopperButton>
            </div>
          </div>

          {/* Card 2: Zero-Code Next Platform Demand Validator */}
          <div className="flex flex-col justify-between rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F] p-6 sm:p-8">
            <div>
              <div className="flex items-center justify-between gap-3">
                <Pill>{dict.betaAndVote.vote.eyebrow}</Pill>
                <Vote className="h-5 w-5 text-[#E7A15A]" />
              </div>

              <h3 className="mt-5 text-xl font-semibold text-[#F4F1EA] sm:text-2xl">
                {dict.betaAndVote.vote.title}
              </h3>
              <p className="mt-2.5 text-sm leading-relaxed text-[#A7A6A3]">
                {dict.betaAndVote.vote.subtitle}
              </p>
            </div>

            <form onSubmit={handleVoteSubmit} className="mt-5 space-y-3.5">
              <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-2">
                {PLATFORM_OPTIONS.map((optionId) => {
                  const isSelected = selectedPlatform === optionId;
                  const copy = dict.betaAndVote.vote.options[optionId];
                  return (
                    <button
                      key={optionId}
                      type="button"
                      onClick={() => {
                        setSelectedPlatform(optionId);
                        if (voteState === "submitted") setVoteState("idle");
                      }}
                      aria-pressed={isSelected}
                      className={cn(
                        "rounded-2xl border p-4 text-start transition-all focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]",
                        isSelected
                          ? "border-[#E7A15A]/60 bg-[#101114] shadow-copper-glow"
                          : "border-[#F4F1EA]/10 bg-[#101114]/60 hover:border-[#F4F1EA]/25"
                      )}
                    >
                      <div className="flex items-center justify-between gap-2">
                        <span className="text-sm font-semibold text-[#F4F1EA]">
                          {copy.title}
                        </span>
                        <span
                          className={cn(
                            "h-3.5 w-3.5 shrink-0 rounded-full border",
                            isSelected
                              ? "border-[#E7A15A] bg-[#E7A15A]"
                              : "border-[#6E6E73]"
                          )}
                        />
                      </div>
                      <p className="mt-1.5 text-xs leading-relaxed text-[#A7A6A3]">
                        {copy.subtitle}
                      </p>
                    </button>
                  );
                })}
              </div>

              {voteState === "submitted" ? (
                <div className="flex items-center gap-2 rounded-2xl border border-[#E7A15A]/30 bg-[#101114]/80 px-4 py-3 text-xs font-medium text-[#F4F1EA]">
                  <CheckCircle2 className="h-4 w-4 shrink-0 text-[#E7A15A]" />
                  <span>{dict.betaAndVote.vote.successMessage}</span>
                </div>
              ) : (
                <div className="flex flex-col gap-2.5 sm:flex-row">
                  <input
                    type="email"
                    dir="ltr"
                    value={email}
                    onChange={(e) => setEmail(e.target.value)}
                    placeholder={dict.betaAndVote.vote.emailPlaceholder}
                    aria-label={dict.betaAndVote.vote.emailPlaceholder}
                    className="flex-1 rounded-xl border border-[#F4F1EA]/12 bg-[#101114] px-3.5 py-2.5 text-sm text-[#F4F1EA] placeholder:text-[#6E6E73] focus:border-[#E7A15A] focus:outline-none focus:ring-1 focus:ring-[#E7A15A]"
                  />
                  <CopperButton
                    type="submit"
                    disabled={voteState === "submitting"}
                    className="shrink-0"
                  >
                    <span>
                      {voteState === "submitting"
                        ? dict.betaAndVote.vote.submittingButton
                        : dict.betaAndVote.vote.submitButton}
                    </span>
                  </CopperButton>
                </div>
              )}
            </form>
          </div>
        </div>
      </div>
    </section>
  );
}
