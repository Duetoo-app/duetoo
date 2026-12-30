"use client";

import { useState } from "react";
import { Check, Cpu, Smartphone, Tablet } from "lucide-react";
import type { Locale } from "@/lib/utils";
import { cn, isRtl } from "@/lib/utils";

interface DeviceProfile {
  id: string;
  brand: string;
  code: string;
  kind: "tablet" | "phone";
  badgeAr: string;
  badgeEn: string;
  headlineAr: string;
  headlineEn: string;
  perksAr: string[];
  perksEn: string[];
}

const DEVICES: DeviceProfile[] = [
  {
    id: "huawei",
    brand: "Huawei MatePad",
    code: "NO-GMS · APK",
    kind: "tablet",
    badgeAr: "شغال 100% بدون خدمات جوجل",
    badgeEn: "100% No Google Services Required",
    headlineAr: "أخيرًا MatePad و HarmonyOS بيشتغلوا كشاشة ماك أصلية.",
    headlineEn: "Huawei MatePad & HarmonyOS finally work as a native Mac display.",
    perksAr: [
      "ملف APK مباشر بدون الاعتماد على Google Play Services",
      "تمديد شاشة 60fps عبر Wi-Fi أو سلك USB-C",
      "سحب ملفات وحافظة مشتركة مباشرة مع الماك",
    ],
    perksEn: [
      "Direct APK install with zero Google Play Services dependency",
      "Smooth 60fps extended display over Wi-Fi or USB-C",
      "Direct File Drop and Shared Clipboard with macOS",
    ],
  },
  {
    id: "samsung",
    brand: "Samsung Galaxy Tab",
    code: "AMOLED · S PEN",
    kind: "tablet",
    badgeAr: "مثالي لشاشات OLED والقلم",
    badgeEn: "Built for OLED & Stylus Workflows",
    headlineAr: "حوّل شاشة Galaxy Tab المبهرة لثاني شاشة Retina على مكتبك.",
    headlineEn: "Turn your Galaxy Tab OLED into a crisp HiDPI second Mac monitor.",
    perksAr: [
      "دعم اللمس المباشر والقلم داخل نوافذ الماك",
      "ماوس وكيبورد واحد يعدّوا بين الماك والتابلت (Shared KM)",
      "اتصال تلقائي فوري في المرات الجاية (Zero-Tap)",
    ],
    perksEn: [
      "Touch and stylus input straight into macOS windows",
      "Single keyboard & mouse crossing seamlessly (Shared KM)",
      "Zero-tap automatic reconnect for trusted devices",
    ],
  },
  {
    id: "xiaomi",
    brand: "Xiaomi / Redmi Pad",
    code: "USB-C · 60FPS",
    kind: "tablet",
    badgeAr: "أداء ثابت على الواي فاي و USB-C",
    badgeEn: "Crisp Performance on Wi-Fi & USB-C",
    headlineAr: "استغل شاشة Xiaomi Pad الكبيرة في الكود أو المونتاج أو المذاكرة.",
    headlineEn: "Put your Xiaomi Pad to work for code, reference docs, or timelines.",
    perksAr: [
      "ضغط فيديو HEVC / H.264 بوضوح عالي للنصوص الدقيقة",
      "تبديل سريع بين التمديد (Extend) والمرآة (Mirror)",
      "بدون أي حساب سحابي أو اشتراك شهري",
    ],
    perksEn: [
      "Sharp HEVC / H.264 streaming tailored for crisp text",
      "Instant switch between Extend and Mirror modes",
      "Zero cloud accounts or forced recurring fees",
    ],
  },
  {
    id: "lenovo",
    brand: "Lenovo Tab",
    code: "ANDROID 8+",
    kind: "tablet",
    badgeAr: "بيحيي التابلت اللي عندك",
    badgeEn: "Breathe New Life Into Any Tablet",
    headlineAr: "حتى لو تابلت أندرويد قديم شوية — Duetoo بيشتغل من Android 8.",
    headlineEn: "Even older Android tablets work smoothly starting from Android 8.",
    perksAr: [
      "تطبيق استقبال خفيف جدًا على البطارية والذاكرة",
      "اتصال محلي مشفّر بالكامل على شبكتك",
      "اربط أكتر من تابلت بنفس الماك في نفس الوقت (Pro)",
    ],
    perksEn: [
      "Lightweight native Android receiver with hardware decoding",
      "End-to-end encrypted local transport",
      "Connect multiple tablets simultaneously on Pro",
    ],
  },
  {
    id: "phone",
    brand: "Android Phone",
    code: "REVERSE CAST",
    kind: "phone",
    badgeAr: "موبايلك جوّه شاشة الماك",
    badgeEn: "Your Phone Right Inside macOS",
    headlineAr: "افتح تطبيقات الموبايل ورد على رسايلك من كيبورد الماك.",
    headlineEn: "Mirror and control your Android phone from a floating Mac window.",
    perksAr: [
      "عرض وتحكم كامل في شاشة الموبايل من الماك (Reverse Cast)",
      "إشعارات الأندرويد ونسخ أكواد التحقق مباشرة على الماك",
      "سحب الصور والملفات من الموبايل للماك في ثانية",
    ],
    perksEn: [
      "Full view & keyboard/trackpad control in a floating Mac window",
      "Android notifications and Shared Clipboard on macOS",
      "Instant local File Drop between phone and Mac",
    ],
  },
];

interface DeviceShowcaseSectionProps {
  locale: Locale;
}

export function DeviceShowcaseSection({ locale }: DeviceShowcaseSectionProps) {
  const rtl = isRtl(locale);
  const [selectedId, setSelectedId] = useState<string>(DEVICES[0].id);
  const active = DEVICES.find((d) => d.id === selectedId) ?? DEVICES[0];

  return (
    <section className="relative border-t border-white/[0.06] py-20 sm:py-24">
      <div className="mx-auto max-w-5xl px-4 sm:px-6 lg:px-8">
        <div className="mx-auto max-w-2xl text-center">
          <span className="inline-flex items-center gap-2 rounded-full border border-white/15 bg-[#17191E] px-3.5 py-1 text-xs font-semibold text-[#F4F1EA]">
            <Cpu className="h-3.5 w-3.5 text-[#E7A15A]" aria-hidden="true" />
            {rtl ? "كل أجهزة الأندرويد على راسنا" : "Works With Your Android"}
          </span>
          <h2 className="mt-4 text-3xl font-bold tracking-tight text-[#F4F1EA] sm:text-4xl">
            {rtl
              ? "اختار جهازك وشوف Duetoo هيقدملك إيه."
              : "Pick your device. See what unlocks."}
          </h2>
        </div>

        {/* Device selector tabs */}
        <div className="mt-8 flex flex-wrap items-center justify-center gap-2">
          {DEVICES.map((device) => {
            const selected = device.id === active.id;
            return (
              <button
                key={device.id}
                type="button"
                onClick={() => setSelectedId(device.id)}
                className={cn(
                  "inline-flex items-center gap-2 rounded-full border px-4 py-2 text-xs font-semibold transition-all sm:text-sm",
                  selected
                    ? "border-[#E7A15A] bg-[#E7A15A] text-[#1A1208]"
                    : "border-white/10 bg-[#17191E] text-[#D8D4CA] hover:border-white/25"
                )}
              >
                {device.kind === "phone" ? (
                  <Smartphone className="h-3.5 w-3.5" aria-hidden="true" />
                ) : (
                  <Tablet className="h-3.5 w-3.5" aria-hidden="true" />
                )}
                <span>{device.brand}</span>
              </button>
            );
          })}
        </div>

        {/* Hardware boarding-pass style card */}
        <div className="mt-8 overflow-hidden rounded-3xl border border-white/10 bg-[#17191E] p-6 sm:p-8">
          <div className="flex flex-wrap items-center justify-between gap-3 border-b border-dashed border-white/10 pb-5">
            <div className="flex items-center gap-3">
              <span className="rounded-lg border border-[#E7A15A]/40 bg-[#E7A15A]/12 px-2.5 py-1 font-mono text-xs font-semibold text-[#E7A15A]">
                {active.code}
              </span>
              <span className="text-base font-bold text-[#F4F1EA]">
                {active.brand}
              </span>
            </div>
            <span className="rounded-full bg-[#34D399]/12 px-3 py-1 text-xs font-semibold text-[#34D399]">
              {rtl ? active.badgeAr : active.badgeEn}
            </span>
          </div>

          <h3 className="mt-6 text-xl font-bold text-[#F4F1EA] sm:text-2xl">
            {rtl ? active.headlineAr : active.headlineEn}
          </h3>

          <ul className="mt-5 grid grid-cols-1 gap-3 sm:grid-cols-3">
            {(rtl ? active.perksAr : active.perksEn).map((perk) => (
              <li
                key={perk}
                className="flex items-start gap-2.5 rounded-2xl border border-white/[0.07] bg-[#101114] p-4 text-sm text-[#D8D4CA]"
              >
                <Check
                  className="mt-0.5 h-4 w-4 shrink-0 text-[#E7A15A]"
                  aria-hidden="true"
                />
                <span>{perk}</span>
              </li>
            ))}
          </ul>
        </div>
      </div>
    </section>
  );
}
