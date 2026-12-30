"use client";

import { useState } from "react";
import { ArrowRight, CheckCircle2, Sparkles, XCircle } from "lucide-react";
import type { Locale } from "@/lib/utils";
import { cn, isRtl } from "@/lib/utils";

interface PainScenario {
  id: string;
  label: string;
  withoutTitle: string;
  withoutSteps: string[];
  withoutVerdict: string;
  withTitle: string;
  withSteps: string[];
  withVerdict: string;
}

const AR_SCENARIOS: PainScenario[] = [
  {
    id: "cafe",
    label: "شاشة تانية في الكافيه",
    withoutTitle: "تابلت أندرويد ممتاز… مرمي في الشنطة",
    withoutSteps: [
      "تفتح Apple Sidecar فيقولك: محتاج آيباد بنفس حساب Apple ID.",
      "تنزّل برنامج شاشة تانية فيطلب منك اشتراك شهري أو حساب سحابي.",
      "ترجع تشتغل على شاشة اللابتوب الصغيرة لوحدها وتبدّل بين النوافذ طول اليوم.",
    ],
    withoutVerdict: "إحباط وتشتيت — وفلوس تابلت مش مستغل",
    withTitle: "ثانيتين بالـ QR أو كابل USB-C… وبقت شاشتك التانية",
    withSteps: [
      "افتح Duetoo على الماك والتابلت (حتى لو Huawei بدون خدمات جوجل).",
      "امسح الـ QR أو وصّل كابل USB-C لأداء 60fps وزمن استجابة لحظي.",
      "اسحب الكود أو السلايدز أو المتصفح على التابلت كشاشة ماك حقيقية.",
    ],
    withVerdict: "مساحة شغل مضاعفة في أي مكان — محليًا 100%",
  },
  {
    id: "files",
    label: "نقل صورة أو PDF بين الماك والموبايل",
    withoutTitle: "تبعت لنفسك على تليجرام أو واتساب!",
    withoutSteps: [
      "مفيش AirDrop بين الماك والأندرويد.",
      "ترفع الملف على تليجرام أو Google Drive وتستنى التحميل.",
      "ترجع تفتح التابلت وتنزّله تاني وتدور عليه في الفولدرات.",
    ],
    withoutVerdict: "4 خطوات مملة علشان تنقل ملف 5 ميجا",
    withTitle: "اسحب الملف وسيبه… يوصل في ثانية",
    withSteps: [
      "اسحب أي صورة أو PDF من الماك لـ Duetoo File Drop.",
      "يتنقل مباشرة على الشبكة المحلية المشفرة بدون إنترنت.",
      "يتحفظ فورًا في Downloads/Duetoo على التابلت أو الموبايل.",
    ],
    withVerdict: "أسرع من AirDrop وشغال بدون إنترنت",
  },
  {
    id: "phone",
    label: "الرد على الموبايل وأنت مركز على الماك",
    withoutTitle: "كل 5 دقايق تسيب الكيبورد وتمسك الموبايل",
    withoutSteps: [
      "إشعار مهم ييجي على الأندرويد فتسيب شغلك وتمسك التليفون.",
      "تفتح تطبيق، تنسخ كود تحقق أو لينك، وتكتبه يدويًا على الماك.",
      "تركيزك يضيع في كل مرة.",
    ],
    withoutVerdict: "تقطيع مستمر لتركيزك طول اليوم",
    withTitle: "شاشة موبايلك وإشعاراتك جوّه الماك",
    withSteps: [
      "افتح شاشة الأندرويد في نافذة عائمة أنيقة على الماك (Reverse Cast).",
      "اكتب وردّ مباشرة بكيبورد وماوس الماك.",
      "انسخ هنا والزق هناك بالحافظة المشتركة (Shared Clipboard).",
    ],
    withVerdict: "إيدك ما بتسيبش الكيبورد",
  },
];

const EN_SCENARIOS: PainScenario[] = [
  {
    id: "cafe",
    label: "Second screen on the go",
    withoutTitle: "A great Android tablet… sitting unused in your bag",
    withoutSteps: [
      "Apple Sidecar refuses to connect unless you buy an iPad on the same Apple ID.",
      "Most third-party display apps force monthly subscriptions or cloud logins.",
      "You stay cramped on one laptop screen switching tabs all day.",
    ],
    withoutVerdict: "Wasted hardware and constant window juggling",
    withTitle: "Scan a local QR or plug USB-C — instant Mac display",
    withSteps: [
      "Open Duetoo on Mac and Android (even Huawei MatePad with zero Google Services).",
      "Connect over Wi-Fi or plug in USB-C for crisp 60fps ultra-low latency.",
      "Drag code, docs, or Figma onto your tablet as a true extended macOS display.",
    ],
    withVerdict: "Double your workspace anywhere — 100% local",
  },
  {
    id: "files",
    label: "Sending a file across devices",
    withoutTitle: "Messaging yourself on Telegram just to move a PDF",
    withoutSteps: [
      "No AirDrop between macOS and Android.",
      "Upload to cloud storage or Saved Messages, wait, then re-download.",
      "Hunt through folders on the other device.",
    ],
    withoutVerdict: "Four tedious steps for a 5 MB file",
    withTitle: "Drag, drop, done in one second",
    withSteps: [
      "Drop any photo, slide deck, or PDF into Duetoo File Drop.",
      "Transfers directly over encrypted local LAN with zero internet required.",
      "Lands straight in Downloads/Duetoo ready to open.",
    ],
    withVerdict: "AirDrop-like speed between Mac and Android",
  },
  {
    id: "phone",
    label: "Answering your phone while coding",
    withoutTitle: "Picking up your phone every 5 minutes",
    withoutSteps: [
      "A message or 2FA code arrives on Android, pulling your hands off the keyboard.",
      "You manually retype links or codes onto your Mac.",
      "Your deep-work flow breaks every single time.",
    ],
    withoutVerdict: "Constant context switching",
    withTitle: "Your Android screen & clipboard right on Mac",
    withSteps: [
      "Open your Android screen in a sleek floating Mac window (Reverse Cast).",
      "Reply directly using your Mac keyboard and trackpad.",
      "Copy on one device and paste on the other with Shared Clipboard.",
    ],
    withVerdict: "Hands stay on your MacBook",
  },
];

interface BeforeAfterPainSectionProps {
  locale: Locale;
}

export function BeforeAfterPainSection({ locale }: BeforeAfterPainSectionProps) {
  const rtl = isRtl(locale);
  const scenarios = rtl ? AR_SCENARIOS : EN_SCENARIOS;
  const [mode, setMode] = useState<"without" | "with">("with");
  const [scenarioIndex, setScenarioIndex] = useState(0);
  const current = scenarios[scenarioIndex];
  const isWith = mode === "with";

  return (
    <section className="relative border-t border-white/[0.06] py-20 sm:py-24">
      <div className="mx-auto max-w-5xl px-4 sm:px-6 lg:px-8">
        <div className="mx-auto max-w-2xl text-center">
          <span className="inline-flex items-center gap-2 rounded-full border border-[#E7A15A]/30 bg-[#E7A15A]/10 px-3.5 py-1 text-xs font-semibold tracking-wide text-[#E7A15A]">
            <Sparkles className="h-3.5 w-3.5" aria-hidden="true" />
            {rtl ? "الفرق اللي هتحسه من أول يوم" : "Why Duetoo"}
          </span>
          <h2 className="mt-4 text-3xl font-bold tracking-tight text-[#F4F1EA] sm:text-4xl">
            {rtl ? (
              <>
                قبل Duetoo كنت بتلف حوالين نفسك.{" "}
                <span className="text-[#E7A15A]">دلوقتي جهاز واحد.</span>
              </>
            ) : (
              <>
                Stop fighting two ecosystems.{" "}
                <span className="text-[#E7A15A]">Work as one.</span>
              </>
            )}
          </h2>
        </div>

        {/* Scenario selector pills */}
        <div className="mt-8 flex flex-wrap items-center justify-center gap-2">
          {scenarios.map((item, idx) => (
            <button
              key={item.id}
              type="button"
              onClick={() => setScenarioIndex(idx)}
              className={cn(
                "rounded-full border px-4 py-2 text-xs font-medium transition-all sm:text-sm",
                scenarioIndex === idx
                  ? "border-[#E7A15A]/60 bg-[#E7A15A]/15 text-[#F4F1EA]"
                  : "border-white/10 bg-[#17191E] text-[#A8A59C] hover:border-white/20 hover:text-[#F4F1EA]"
              )}
            >
              {item.label}
            </button>
          ))}
        </div>

        {/* Interactive Before / After Card */}
        <div
          className={cn(
            "mt-8 overflow-hidden rounded-3xl border p-6 transition-all duration-300 sm:p-8",
            isWith
              ? "border-[#E7A15A]/45 bg-gradient-to-br from-[#17191E] via-[#1B1D24] to-[#231C14]"
              : "border-[#C96B59]/40 bg-gradient-to-br from-[#1A1516] via-[#17191E] to-[#1D1516]"
          )}
        >
          {/* Toggle switch */}
          <div className="flex flex-wrap items-center justify-between gap-4">
            <div className="inline-flex rounded-full border border-white/10 bg-[#101114] p-1">
              <button
                type="button"
                onClick={() => setMode("without")}
                className={cn(
                  "rounded-full px-4 py-1.5 text-xs font-semibold transition-all sm:text-sm",
                  !isWith
                    ? "bg-[#C96B59]/25 text-[#F4B8AC]"
                    : "text-[#A8A59C] hover:text-[#F4F1EA]"
                )}
              >
                {rtl ? "من غير Duetoo" : "Without Duetoo"}
              </button>
              <button
                type="button"
                onClick={() => setMode("with")}
                className={cn(
                  "rounded-full px-4 py-1.5 text-xs font-semibold transition-all sm:text-sm",
                  isWith
                    ? "bg-[#E7A15A] text-[#1A1208]"
                    : "text-[#A8A59C] hover:text-[#F4F1EA]"
                )}
              >
                {rtl ? "مع Duetoo" : "With Duetoo"}
              </button>
            </div>

            <button
              type="button"
              onClick={() =>
                setScenarioIndex((prev) => (prev + 1) % scenarios.length)
              }
              className="inline-flex items-center gap-1.5 text-xs font-medium text-[#A8A59C] transition hover:text-[#E7A15A]"
            >
              <span>{rtl ? "مثال تاني" : "Next scenario"}</span>
              <ArrowRight
                className={cn("h-3.5 w-3.5", rtl && "rotate-180")}
                aria-hidden="true"
              />
            </button>
          </div>

          <h3 className="mt-6 text-xl font-bold text-[#F4F1EA] sm:text-2xl">
            {isWith ? current.withTitle : current.withoutTitle}
          </h3>

          <ul className="mt-5 space-y-3">
            {(isWith ? current.withSteps : current.withoutSteps).map((step) => (
              <li
                key={step}
                className="flex items-start gap-3 text-sm text-[#D8D4CA] sm:text-base"
              >
                {isWith ? (
                  <CheckCircle2
                    className="mt-0.5 h-5 w-5 shrink-0 text-[#34D399]"
                    aria-hidden="true"
                  />
                ) : (
                  <XCircle
                    className="mt-0.5 h-5 w-5 shrink-0 text-[#C96B59]"
                    aria-hidden="true"
                  />
                )}
                <span>{step}</span>
              </li>
            ))}
          </ul>

          <div
            className={cn(
              "mt-6 inline-flex items-center gap-2 rounded-full border px-4 py-1.5 text-xs font-semibold sm:text-sm",
              isWith
                ? "border-[#34D399]/30 bg-[#34D399]/10 text-[#34D399]"
                : "border-[#C96B59]/30 bg-[#C96B59]/10 text-[#F4B8AC]"
            )}
          >
            {isWith ? current.withVerdict : current.withoutVerdict}
          </div>
        </div>
      </div>
    </section>
  );
}
