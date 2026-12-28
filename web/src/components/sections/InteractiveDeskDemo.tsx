"use client";

import { useState, type FormEvent } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  ArrowLeftRight,
  Cable,
  Check,
  Circle,
  Clipboard,
  FileText,
  FolderDown,
  Laptop,
  Monitor,
  MousePointer2,
  Pin,
  Play,
  Plus,
  QrCode,
  RotateCw,
  Send,
  SlidersHorizontal,
  Smartphone,
  Square,
  Tablet,
  Triangle,
  Upload,
  Wifi,
  X,
} from "lucide-react";
import type { DemoModeId, SiteDictionary } from "@/content/types";
import { cn, isRtl } from "@/lib/utils";
import { BrandLogo } from "@/components/ui/BrandLogo";
import { CopperButton } from "@/components/ui/CopperButton";
import { LinkArc } from "@/components/ui/LinkArc";
import { SectionHeader } from "@/components/ui/SectionHeader";

interface InteractiveDeskDemoProps {
  dict: SiteDictionary;
}

const MODE_ORDER: DemoModeId[] = ["extend", "reverse", "filedrop"];

/**
 * Warm cream-to-copper switch matching `CopperToggle.swift` in `macos/Sources/Duetoo/ControlCenter`.
 */
function RealCopperToggle({
  checked,
  onChange,
  label,
}: {
  checked: boolean;
  onChange: () => void;
  label: string;
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      onClick={onChange}
      className={cn(
        "relative inline-flex h-5 w-9 shrink-0 items-center rounded-full border transition-all focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]",
        checked
          ? "border-[#F4F1EA]/25 bg-gradient-to-r from-[#F0C88C] to-[#D4843E] shadow-[0_1px_8px_rgba(231,161,90,0.35)]"
          : "border-white/10 bg-white/10"
      )}
    >
      <span
        className={cn(
          "inline-block h-3.5 w-3.5 rounded-full bg-[#F4F1EA] shadow transition-transform",
          checked ? "translate-x-[18px]" : "translate-x-[2px]"
        )}
      />
    </button>
  );
}

/**
 * Authentic live simulation of the real Duetoo v1.0.0 system UI:
 * - macOS side: Real `ControlCenterRootView` (`DisplaysView`, `DevicesView` + `CastViewerWindowController`,
 *   `FileDropTabView` + `IncomingFilePrompt`, and macOS menu-bar status dropdown).
 * - Android side: Real `activity_main.xml` (`Find a host` with `ic_lockup` when disconnected) and
 *   `activity_display.xml` (fullscreen stream + 3-finger overlay chips + `Downloads/Duetoo` toast).
 */
export function InteractiveDeskDemo({ dict }: InteractiveDeskDemoProps) {
  const rtl = isRtl(dict.locale);
  const prefersReducedMotion = useReducedMotion();

  // Synchronized mode across top pills & real macOS Control Center sidebar
  const [mode, setMode] = useState<DemoModeId>("extend");
  const [pulseCount, setPulseCount] = useState(1);

  // Real macOS Control Center state (`ControlCenterStore.swift`)
  const [isStreaming, setIsStreaming] = useState(true);
  const [displayMode, setDisplayMode] = useState<"Extend" | "Mirror">("Extend");
  const [tabletOnRight, setTabletOnRight] = useState(true);
  const [hevcSharpness, setHevcSharpness] = useState(true);
  const [zeroTapReconnect, setZeroTapReconnect] = useState(true);
  const [codeWindowOnTablet, setCodeWindowOnTablet] = useState(true);
  const [menuBarOpen, setMenuBarOpen] = useState(false);
  const [pairingModalOpen, setPairingModalOpen] = useState(false);
  const [transport, setTransport] = useState<"usb" | "wifi">("usb");

  // Real Reverse Cast state (`CastViewerWindowController.swift`)
  const [castPinned, setCastPinned] = useState(true);
  const [castChromeVisible, setCastChromeVisible] = useState(true);
  const [androidScreenApp, setAndroidScreenApp] = useState<"notes" | "home">("notes");
  const [chatMessages, setChatMessages] = useState<string[]>([
    "MatePad 11 connected over encrypted CTRL",
  ]);
  const [draftReply, setDraftReply] = useState("");

  // Real File Drop state (`FileDropTabView.swift` + `IncomingFilePrompt.swift`)
  const [transferProgress, setTransferProgress] = useState<number | null>(100);
  const [lastSentFile, setLastSentFile] = useState("Architecture_Deck_v3.pdf");
  const [incomingOnMac, setIncomingOnMac] = useState(false);
  const [incomingAccepted, setIncomingAccepted] = useState(false);

  // Real Android `DisplayActivity` 3-finger overlay toggle (`activity_display.xml`)
  const [tabletOverlayVisible, setTabletOverlayVisible] = useState(true);

  function selectMode(nextMode: DemoModeId) {
    setMode(nextMode);
    setMenuBarOpen(false);
    setPairingModalOpen(false);
    setPulseCount((c) => c + 1);
    if (!isStreaming) setIsStreaming(true);
  }

  function sendFileMacToTablet(fileName: string) {
    setIsStreaming(true);
    setLastSentFile(fileName);
    setIncomingOnMac(false);
    setPulseCount((c) => c + 1);

    if (prefersReducedMotion) {
      setTransferProgress(100);
      return;
    }

    setTransferProgress(28);
    window.setTimeout(() => setTransferProgress(74), 180);
    window.setTimeout(() => setTransferProgress(100), 380);
  }

  function triggerTabletToMacOffer() {
    setMode("filedrop");
    setIsStreaming(true);
    setIncomingAccepted(false);
    setIncomingOnMac(true);
    setPulseCount((c) => c + 1);
  }

  function handleSendMacKeyboardMessage(e?: FormEvent) {
    e?.preventDefault();
    const text =
      draftReply.trim() ||
      (dict.locale === "ar"
        ? "تم الرد مباشرة من كيبورد الماك ✓"
        : "Sent straight from MacBook keyboard ✓");
    setAndroidScreenApp("notes");
    setChatMessages((prev) => [...prev.slice(-2), text]);
    setDraftReply("");
    setPulseCount((c) => c + 1);
  }

  function triggerPrimaryAction() {
    setPulseCount((c) => c + 1);
    if (!isStreaming) {
      setIsStreaming(true);
      return;
    }
    if (mode === "extend") {
      setDisplayMode("Extend");
      setCodeWindowOnTablet((prev) => !prev);
    } else if (mode === "reverse") {
      handleSendMacKeyboardMessage();
    } else if (mode === "filedrop") {
      sendFileMacToTablet(
        lastSentFile === "Architecture_Deck_v3.pdf"
          ? "UI_Prototype_4K.png"
          : "Architecture_Deck_v3.pdf"
      );
    }
  }

  const activeModeCopy = dict.demo.modes[mode];

  return (
    <section id="demo" className="py-12 sm:py-16 scroll-mt-20">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <SectionHeader
          eyebrow={dict.demo.eyebrow}
          title={dict.demo.title}
          subtitle={dict.demo.subtitle}
        />

        {/* Top Mode Tabs (synced 1:1 with the real Duetoo Control Center sidebar below) */}
        <div className="mt-8 flex flex-wrap items-center justify-center gap-2">
          {MODE_ORDER.map((modeId) => {
            const isSelected = mode === modeId;
            return (
              <button
                key={modeId}
                type="button"
                onClick={() => selectMode(modeId)}
                aria-pressed={isSelected}
                className={cn(
                  "rounded-2xl px-4 py-2.5 text-xs sm:text-sm font-medium transition-all focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]",
                  isSelected
                    ? "bg-copper-cta text-[#101114] font-semibold shadow-copper-glow"
                    : "border border-[#F4F1EA]/10 bg-[#1A1B1F] text-[#A7A6A3] hover:border-[#F4F1EA]/25 hover:text-[#F4F1EA]"
                )}
              >
                {dict.demo.modes[modeId].tab}
              </button>
            );
          })}
        </div>

        {/* Authentic Live Hardware & Software Stage */}
        <div className="mt-6 rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F]/90 p-3.5 sm:p-6 shadow-card">
          {/* Top Telemetry & Transport Bar */}
          <div className="mb-4 flex flex-wrap items-center justify-between gap-3 border-b border-[#F4F1EA]/[0.06] pb-3.5">
            <div className="flex flex-wrap items-center gap-2">
              <span className="inline-flex items-center gap-1.5 rounded-full border border-[#34D399]/25 bg-[#101114] px-3 py-1 text-xs font-medium text-[#F4F1EA]">
                <span
                  className={cn(
                    "h-2 w-2 rounded-full",
                    isStreaming
                      ? "bg-[#34D399] shadow-[0_0_8px_#34D399]"
                      : "bg-[#6E6E73]"
                  )}
                />
                <span>
                  {isStreaming ? dict.demo.connectionPill : "Idle · Ready to Connect"}
                </span>
              </span>

              {/* Clickable USB / Wi-Fi Transport Toggle */}
              <button
                type="button"
                onClick={() => {
                  setTransport((t) => (t === "usb" ? "wifi" : "usb"));
                  setPulseCount((c) => c + 1);
                }}
                className="inline-flex items-center gap-1.5 rounded-full border border-[#F4F1EA]/10 bg-[#101114] px-3 py-1 text-xs text-[#E7A15A] hover:border-[#E7A15A]/40"
              >
                {transport === "usb" ? (
                  <>
                    <Cable className="h-3.5 w-3.5" />
                    <span dir="ltr">USB-C Tunnel · 4 ms</span>
                  </>
                ) : (
                  <>
                    <Wifi className="h-3.5 w-3.5" />
                    <span dir="ltr">5 GHz Wi-Fi · Bonjour</span>
                  </>
                )}
              </button>
            </div>

            <span className="rounded-full border border-[#F4F1EA]/10 bg-[#101114] px-3 py-1 text-xs text-[#A7A6A3]">
              {activeModeCopy.badge}
            </span>
          </div>

          {/* Two Real Devices Side-by-Side: MacBook Pro + Copper Link + Huawei MatePad 11 */}
          <div className="grid grid-cols-1 items-center gap-4 xl:grid-cols-[1.22fr_auto_1fr]">
            {/* ============================================================== */}
            {/* DEVICE 1: REAL macOS DESKTOP + DUETOO CONTROL CENTER           */}
            {/* ============================================================== */}
            <div>
              <div className="mb-2 flex items-center justify-between text-xs text-[#A7A6A3]">
                <span className="inline-flex items-center gap-1.5 font-medium text-[#F4F1EA]">
                  <Laptop className="h-3.5 w-3.5 text-[#E7A15A]" />
                  <span>{dict.demo.macLabel}</span>
                </span>
                <span dir="ltr" className="text-[11px] text-[#6E6E73]">
                  Duetoo Control Center · macOS 14+
                </span>
              </div>

              {/* MacBook Screen Bezel (OS UI locked to LTR just like real macOS) */}
              <div
                dir="ltr"
                className="relative overflow-hidden rounded-2xl border border-[#F4F1EA]/15 bg-[#0C0D10] p-2 sm:p-2.5 shadow-2xl"
              >
                {/* Real macOS Status / Menu Bar */}
                <div className="relative flex items-center justify-between rounded-lg border border-white/[0.06] bg-[#16181D]/95 px-2.5 py-1 text-[10px] text-[#A8A59C]">
                  <div className="flex items-center gap-2.5">
                    <span className="font-bold text-[#F4F1EA]"></span>
                    <span className="font-semibold text-[#F4F1EA]">Duetoo</span>
                    <span className="hidden sm:inline text-[#6E6E73]">File</span>
                    <span className="hidden sm:inline text-[#6E6E73]">Window</span>
                  </div>

                  {/* MacBook Camera Notch */}
                  <div className="hidden sm:block h-2.5 w-14 rounded-b-lg bg-black border-x border-b border-white/[0.06]" />

                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => setMenuBarOpen((v) => !v)}
                      title="Click Duetoo macOS Menu Bar Icon"
                      className={cn(
                        "inline-flex items-center gap-1 rounded px-1.5 py-0.5 transition-colors",
                        menuBarOpen
                          ? "bg-[#E7A15A]/25 text-[#F4F1EA]"
                          : "hover:bg-white/10 text-[#F4F1EA]"
                      )}
                    >
                      {/* Official MenuBarMarkTemplate monochrome mark */}
                      {/* eslint-disable-next-line @next/next/no-img-element */}
                      <img
                        src="/brand/mark-only-mono.svg"
                        alt=""
                        className="h-3 w-auto invert opacity-90"
                      />
                      <span className="text-[9px] font-medium text-[#E7A15A]">
                        Menu
                      </span>
                    </button>
                    <Wifi className="h-3 w-3 text-[#F4F1EA]/80" />
                    <span className="text-[#F4F1EA]/80">9:41</span>
                  </div>

                  {/* Real StatusMenuBuilder.swift Dropdown Menu */}
                  <AnimatePresence>
                    {menuBarOpen && (
                      <motion.div
                        initial={{ opacity: 0, y: -4 }}
                        animate={{ opacity: 1, y: 0 }}
                        exit={{ opacity: 0, y: -4 }}
                        transition={{ duration: 0.14 }}
                        className="absolute right-2 top-7 z-30 w-52 rounded-xl border border-white/15 bg-[#17191E]/95 p-1.5 text-[11px] text-[#F4F1EA] shadow-2xl backdrop-blur-md"
                      >
                        <div className="flex items-center justify-between px-2 py-1 text-[10px] text-[#A8A59C]">
                          <span>Duetoo v1.0.0</span>
                          <span className="text-[#34D399]">
                            {isStreaming ? "● Streaming" : "○ Idle"}
                          </span>
                        </div>
                        <div className="my-1 h-px bg-white/[0.08]" />
                        <button
                          type="button"
                          onClick={() => selectMode("extend")}
                          className="flex w-full items-center justify-between rounded-lg px-2 py-1.5 text-left hover:bg-[#E7A15A]/20"
                        >
                          <span>MatePad 11 ({displayMode})</span>
                          <Check className="h-3 w-3 text-[#E7A15A]" />
                        </button>
                        <button
                          type="button"
                          onClick={() => selectMode("reverse")}
                          className="flex w-full items-center justify-between rounded-lg px-2 py-1.5 text-left hover:bg-[#E7A15A]/20"
                        >
                          <span>Open Reverse Cast Window</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => selectMode("filedrop")}
                          className="flex w-full items-center justify-between rounded-lg px-2 py-1.5 text-left hover:bg-[#E7A15A]/20"
                        >
                          <span>Send File to MatePad…</span>
                        </button>
                        <div className="my-1 h-px bg-white/[0.08]" />
                        <button
                          type="button"
                          onClick={() => {
                            setPairingModalOpen(true);
                            setMenuBarOpen(false);
                          }}
                          className="flex w-full items-center justify-between rounded-lg px-2 py-1.5 text-left text-[#E7A15A] hover:bg-[#E7A15A]/15"
                        >
                          <span>Pair New Device (QR / OTP)…</span>
                        </button>
                      </motion.div>
                    )}
                  </AnimatePresence>
                </div>

                {/* Real `ControlCenterRootView.swift` Window */}
                <div className="relative mt-2 grid min-h-[305px] grid-cols-[126px_1fr] sm:grid-cols-[148px_1fr] overflow-hidden rounded-xl border border-white/[0.09] bg-[#101114]">
                  {/* LEFT SIDEBAR (`ControlCenterSidebar.swift`) */}
                  <div className="flex flex-col justify-between border-r border-white/[0.08] bg-[linear-gradient(155deg,rgba(38,27,18,0.52),rgba(22,20,18,0.72),rgba(16,17,20,0.94))] p-2.5">
                    <div>
                      {/* macOS Window Traffic Lights */}
                      <div className="flex items-center gap-1.5 px-1">
                        <span className="h-2.5 w-2.5 rounded-full bg-[#FF5F57]" />
                        <span className="h-2.5 w-2.5 rounded-full bg-[#FEBC2E]" />
                        <span className="h-2.5 w-2.5 rounded-full bg-[#28C840]" />
                      </div>

                      {/* Official BrandLockup (`static-lockup-transparent.svg` with connected `oo`) */}
                      <div className="mt-3 mb-3 px-1">
                        <BrandLogo variant="compact" imgClassName="h-6 w-auto" />
                      </div>

                      {/* Sidebar Navigation Items */}
                      <div className="space-y-1">
                        {(
                          [
                            { id: "extend", label: "Displays", icon: Monitor },
                            { id: "reverse", label: "Devices", icon: Tablet },
                            { id: "filedrop", label: "File Drop", icon: FolderDown },
                          ] as const
                        ).map((tab) => {
                          const active = mode === tab.id;
                          const Icon = tab.icon;
                          return (
                            <div key={tab.id}>
                              <button
                                type="button"
                                onClick={() => selectMode(tab.id)}
                                className={cn(
                                  "flex w-full items-center gap-2 rounded-lg px-2 py-1.5 text-left text-[11px] transition-all",
                                  active
                                    ? "border border-[#E7A15A]/30 bg-gradient-to-r from-[#E7A15A]/25 to-[#D4843E]/10 font-semibold text-[#F4F1EA]"
                                    : "text-[#F4F1EA]/70 hover:bg-white/[0.04] hover:text-[#F4F1EA]"
                                )}
                              >
                                <Icon
                                  className={cn(
                                    "h-3.5 w-3.5 shrink-0",
                                    active ? "text-[#E7A15A]" : "text-[#A8A59C]"
                                  )}
                                />
                                <span className="truncate">{tab.label}</span>
                              </button>

                              {/* Paired Device Sublist under Devices */}
                              {tab.id === "reverse" && (
                                <div className="mt-1 ml-3 flex items-center gap-1.5 rounded-md bg-white/[0.04] px-2 py-1 text-[10px] text-[#F4F1EA]/90">
                                  <span
                                    className={cn(
                                      "h-1.5 w-1.5 shrink-0 rounded-full",
                                      isStreaming
                                        ? "bg-[#34D399] shadow-[0_0_6px_#34D399]"
                                        : "bg-[#A8A59C]/50"
                                    )}
                                  />
                                  <span className="truncate">MatePad 11</span>
                                </div>
                              )}
                            </div>
                          );
                        })}

                        <div className="flex items-center gap-2 px-2 py-1.5 text-[11px] text-[#A8A59C]/65">
                          <Clipboard className="h-3.5 w-3.5 shrink-0" />
                          <span>Clipboard</span>
                        </div>
                        <div className="flex items-center gap-2 px-2 py-1.5 text-[11px] text-[#A8A59C]/65">
                          <SlidersHorizontal className="h-3.5 w-3.5 shrink-0" />
                          <span>Settings</span>
                        </div>
                      </div>
                    </div>

                    {/* Sidebar Footer (`deviceFooter`) */}
                    <div className="border-t border-white/[0.08] pt-2">
                      <div className="flex items-center justify-between gap-1.5">
                        <div className="flex min-w-0 items-center gap-1.5">
                          <span
                            className={cn(
                              "h-2 w-2 shrink-0 rounded-full",
                              isStreaming
                                ? "bg-[#34D399] shadow-[0_0_6px_#34D399]"
                                : "bg-[#A8A59C]/40"
                            )}
                          />
                          <div className="min-w-0">
                            <p className="truncate text-[10px] font-semibold text-[#F4F1EA]">
                              MatePad 11
                            </p>
                            <p className="truncate text-[9px] text-[#A8A59C]">
                              {isStreaming
                                ? transport === "usb"
                                  ? "USB · 60 FPS"
                                  : "Wi-Fi · 60 FPS"
                                : "Paused"}
                            </p>
                          </div>
                        </div>
                        {transport === "usb" ? (
                          <Cable className="h-3 w-3 shrink-0 text-[#A8A59C]" />
                        ) : (
                          <Wifi className="h-3 w-3 shrink-0 text-[#A8A59C]" />
                        )}
                      </div>
                    </div>
                  </div>

                  {/* RIGHT MAIN STAGE (`DisplaysView` / `DevicesView` / `FileDropTabView`) */}
                  <div className="relative flex flex-col justify-between bg-[#101114] p-3 sm:p-3.5">
                    {/* ------------ TAB 1: DISPLAYS VIEW ------------ */}
                    {mode === "extend" && (
                      <div className="flex h-full flex-col justify-between gap-2.5">
                        <div className="flex items-center justify-between border-b border-white/[0.08] pb-2">
                          <div>
                            <p className="text-xs font-semibold text-[#F4F1EA]">
                              Displays
                            </p>
                            <p className="text-[10px] text-[#A8A59C]">
                              2560×1600 HiDPI Virtual Display
                            </p>
                          </div>
                          <span className="rounded-full border border-white/10 bg-[#17191E] px-2 py-0.5 text-[9px] font-medium text-[#34D399]">
                            {isStreaming ? "● 60 FPS · HEVC" : "○ Standby"}
                          </span>
                        </div>

                        {/* `DisplayArrangementCanvas.swift` */}
                        <div className="relative rounded-xl border border-white/[0.08] bg-[#131519] p-2.5">
                          <div className="flex items-center justify-between">
                            <span className="text-[10px] font-semibold text-[#F4F1EA]">
                              Display Arrangement
                            </span>
                            <div className="flex items-center gap-1.5">
                              <button
                                type="button"
                                onClick={() => setTabletOnRight((v) => !v)}
                                className="rounded-full border border-white/10 bg-white/[0.04] px-2 py-0.5 text-[9px] text-[#A8A59C] hover:text-[#F4F1EA]"
                              >
                                Swap L⇄R
                              </button>
                              <button
                                type="button"
                                onClick={() => setIsStreaming((s) => !s)}
                                className={cn(
                                  "inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-[9px] font-semibold transition-colors",
                                  isStreaming
                                    ? "bg-white/10 text-[#F4F1EA] hover:bg-white/15"
                                    : "bg-gradient-to-r from-[#F0C88C] to-[#D4843E] text-[#1A1208]"
                                )}
                              >
                                <Play className="h-2.5 w-2.5" />
                                <span>{isStreaming ? "Stop Stream" : "Start Stream"}</span>
                              </button>
                            </div>
                          </div>

                          {/* Spatial Display Tiles */}
                          <div className="mt-2.5 flex items-center justify-center gap-1.5 rounded-lg border border-dashed border-white/[0.09] py-3 px-2">
                            {!tabletOnRight && (
                              <button
                                type="button"
                                onClick={() => setCodeWindowOnTablet((v) => !v)}
                                className="flex h-12 w-16 flex-col items-center justify-center rounded-lg border border-[#E7A15A] bg-[#E7A15A]/15 text-[9px] font-semibold text-[#F4F1EA] shadow-[0_0_15px_rgba(231,161,90,0.2)]"
                              >
                                <span>MatePad</span>
                                <span className="text-[8px] text-[#E7A15A]">
                                  {displayMode}
                                </span>
                              </button>
                            )}

                            <div className="flex h-14 w-24 flex-col items-center justify-center rounded-lg border border-white/20 bg-[#1C1F27] text-[9px] font-medium text-[#F4F1EA]">
                              <span>MacBook Pro</span>
                              <span className="text-[8px] text-[#A8A59C]">Main</span>
                            </div>

                            {tabletOnRight && (
                              <button
                                type="button"
                                onClick={() => setCodeWindowOnTablet((v) => !v)}
                                className="flex h-12 w-16 flex-col items-center justify-center rounded-lg border border-[#E7A15A] bg-[#E7A15A]/15 text-[9px] font-semibold text-[#F4F1EA] shadow-[0_0_15px_rgba(231,161,90,0.2)]"
                              >
                                <span>MatePad</span>
                                <span className="text-[8px] text-[#E7A15A]">
                                  {displayMode}
                                </span>
                              </button>
                            )}
                          </div>
                        </div>

                        {/* Real `BentoFeatureCard` Row with Interactive `CopperToggle`s */}
                        <div className="grid grid-cols-3 gap-1.5">
                          <div className="rounded-xl border border-white/[0.08] bg-[#17191E] p-2">
                            <p className="text-[9px] font-semibold text-[#F4F1EA]">
                              Display Mode
                            </p>
                            <div className="mt-1.5 grid grid-cols-2 rounded-lg bg-[#101114] p-0.5 text-[9px]">
                              {(["Extend", "Mirror"] as const).map((m) => (
                                <button
                                  key={m}
                                  type="button"
                                  onClick={() => setDisplayMode(m)}
                                  className={cn(
                                    "rounded-md py-0.5 font-medium transition-colors",
                                    displayMode === m
                                      ? "bg-[#E7A15A] text-[#1A1208] font-semibold"
                                      : "text-[#A8A59C]"
                                  )}
                                >
                                  {m}
                                </button>
                              ))}
                            </div>
                          </div>

                          <div className="flex flex-col justify-between rounded-xl border border-white/[0.08] bg-[#17191E] p-2">
                            <p className="text-[9px] font-semibold text-[#F4F1EA]">
                              Sharpness HEVC
                            </p>
                            <div className="mt-1 flex items-center justify-between">
                              <span className="text-[8px] text-[#A8A59C]">HiDPI</span>
                              <RealCopperToggle
                                checked={hevcSharpness}
                                onChange={() => setHevcSharpness((v) => !v)}
                                label="Toggle Sharpness & HEVC"
                              />
                            </div>
                          </div>

                          <div className="flex flex-col justify-between rounded-xl border border-white/[0.08] bg-[#17191E] p-2">
                            <p className="text-[9px] font-semibold text-[#F4F1EA]">
                              Auto-Connect
                            </p>
                            <div className="mt-1 flex items-center justify-between">
                              <span className="text-[8px] text-[#A8A59C]">Zero-tap</span>
                              <RealCopperToggle
                                checked={zeroTapReconnect}
                                onChange={() => setZeroTapReconnect((v) => !v)}
                                label="Toggle Zero-Tap Auto-Connect"
                              />
                            </div>
                          </div>
                        </div>
                      </div>
                    )}

                    {/* ------------ TAB 2: DEVICES + REVERSE CAST WINDOW ------------ */}
                    {mode === "reverse" && (
                      <div className="relative flex h-full flex-col justify-between">
                        <div className="flex items-center justify-between border-b border-white/[0.08] pb-2">
                          <div>
                            <p className="text-xs font-semibold text-[#F4F1EA]">
                              Devices · Reverse Cast
                            </p>
                            <p className="text-[10px] text-[#A8A59C]">
                              Control Android live inside macOS
                            </p>
                          </div>
                          <button
                            type="button"
                            onClick={() => setPairingModalOpen(true)}
                            className="inline-flex items-center gap-1 rounded-lg bg-gradient-to-r from-[#F0C88C] to-[#D4843E] px-2.5 py-1 text-[10px] font-semibold text-[#1A1208]"
                          >
                            <Plus className="h-3 w-3" />
                            <span>Pair Device</span>
                          </button>
                        </div>

                        {/* Authentic Floating `CastViewerWindowController` */}
                        <div
                          onMouseEnter={() => setCastChromeVisible(true)}
                          onMouseLeave={() => setCastChromeVisible(castPinned)}
                          className="my-auto mx-auto w-full max-w-[290px] rounded-2xl border border-[#E7A15A]/35 bg-[#101114] p-2 shadow-[0_12px_32px_rgba(0,0,0,0.75)]"
                        >
                          {/* Auto-hiding Header Bar */}
                          <div
                            className={cn(
                              "flex items-center justify-between rounded-lg border border-white/[0.08] bg-[#17191E] px-2 py-1 text-[10px] transition-opacity duration-200",
                              castChromeVisible ? "opacity-100" : "opacity-30"
                            )}
                          >
                            <span className="font-medium text-[#F4F1EA]">
                              Duetoo — MatePad 11
                            </span>
                            <div className="flex items-center gap-1.5">
                              <button
                                type="button"
                                onClick={() => setCastPinned((p) => !p)}
                                title="Pin window chrome"
                                className={cn(
                                  "rounded p-0.5",
                                  castPinned
                                    ? "bg-[#E7A15A]/20 text-[#E7A15A]"
                                    : "text-[#A8A59C]"
                                )}
                              >
                                <Pin className="h-3 w-3" />
                              </button>
                              <RotateCw className="h-3 w-3 text-[#A8A59C]" />
                            </div>
                          </div>

                          {/* Live Interactive Android Screen inside Mac */}
                          <div className="my-1.5 rounded-xl border border-white/[0.06] bg-[#131519] p-2.5">
                            {androidScreenApp === "notes" ? (
                              <div>
                                <div className="space-y-1 max-h-[68px] overflow-y-auto">
                                  {chatMessages.map((msg, i) => (
                                    <div
                                      key={`${msg}-${i}`}
                                      className="rounded-lg bg-[#1C1F27] px-2 py-1 text-[10px] text-[#F4F1EA]"
                                    >
                                      {msg}
                                    </div>
                                  ))}
                                </div>
                                <form
                                  onSubmit={handleSendMacKeyboardMessage}
                                  className="mt-2 flex items-center gap-1"
                                >
                                  <input
                                    type="text"
                                    value={draftReply}
                                    onChange={(e) => setDraftReply(e.target.value)}
                                    placeholder="Type with Mac keyboard…"
                                    className="min-w-0 flex-1 rounded-lg border border-[#343846] bg-[#101114] px-2 py-1 text-[10px] text-[#F4F1EA] placeholder:text-[#6E6E73] focus:border-[#E7A15A] focus:outline-none"
                                  />
                                  <button
                                    type="submit"
                                    aria-label="Send reply to Android"
                                    className="rounded-lg bg-[#E7A15A] p-1 text-[#1A1208]"
                                  >
                                    <Send className="h-3 w-3" />
                                  </button>
                                </form>
                              </div>
                            ) : (
                              <div className="grid grid-cols-3 gap-2 py-2 text-center text-[9px] text-[#F4F1EA]">
                                <button
                                  type="button"
                                  onClick={() => setAndroidScreenApp("notes")}
                                  className="rounded-lg border border-[#E7A15A]/30 bg-[#1C1F27] p-1.5 hover:border-[#E7A15A]"
                                >
                                  Messages
                                </button>
                                <button
                                  type="button"
                                  onClick={() => setAndroidScreenApp("notes")}
                                  className="rounded-lg border border-white/10 bg-[#1C1F27] p-1.5"
                                >
                                  Files
                                </button>
                                <button
                                  type="button"
                                  onClick={() => setAndroidScreenApp("notes")}
                                  className="rounded-lg border border-white/10 bg-[#1C1F27] p-1.5"
                                >
                                  Duetoo
                                </button>
                              </div>
                            )}
                          </div>

                          {/* Docked Bottom Android Navigation Bar (`◁ ○ □`) */}
                          <div className="flex items-center justify-around rounded-lg border border-white/[0.08] bg-[#17191E] py-1 text-[#F4F1EA]/80">
                            <button
                              type="button"
                              onClick={() => setAndroidScreenApp("notes")}
                              aria-label="Android Back"
                              className="rounded px-2 py-0.5 hover:bg-white/10 hover:text-[#E7A15A]"
                            >
                              <Triangle className="h-3 w-3 -rotate-90" />
                            </button>
                            <button
                              type="button"
                              onClick={() =>
                                setAndroidScreenApp((a) =>
                                  a === "home" ? "notes" : "home"
                                )
                              }
                              aria-label="Android Home"
                              className="rounded px-2 py-0.5 hover:bg-white/10 text-[#E7A15A]"
                            >
                              <Circle className="h-3 w-3" />
                            </button>
                            <button
                              type="button"
                              onClick={() => setAndroidScreenApp("home")}
                              aria-label="Android Recents"
                              className="rounded px-2 py-0.5 hover:bg-white/10 hover:text-[#E7A15A]"
                            >
                              <Square className="h-3 w-3" />
                            </button>
                          </div>
                        </div>
                      </div>
                    )}

                    {/* ------------ TAB 3: FILE DROP VIEW ------------ */}
                    {mode === "filedrop" && (
                      <div className="flex h-full flex-col justify-between gap-2.5">
                        <div className="flex items-center justify-between border-b border-white/[0.08] pb-2">
                          <div>
                            <p className="text-xs font-semibold text-[#F4F1EA]">
                              File Drop
                            </p>
                            <p className="text-[10px] text-[#A8A59C]">
                              Encrypted SHA-256 · Mac ⇄ Android
                            </p>
                          </div>
                          <button
                            type="button"
                            onClick={triggerTabletToMacOffer}
                            className="rounded-lg border border-[#343846] bg-[#17191E] px-2 py-1 text-[9px] font-medium text-[#E7A15A] hover:border-[#E7A15A]"
                          >
                            Simulate Tablet → Mac
                          </button>
                        </div>

                        {/* `FileDropTabView.swift` Target Card */}
                        <div className="rounded-xl border border-[#E7A15A]/35 bg-[#17191E] p-2.5">
                          <div className="flex items-center justify-between">
                            <div>
                              <p className="text-[11px] font-semibold text-[#F4F1EA]">
                                Huawei MatePad 11
                              </p>
                              <p className="text-[9px] text-[#A8A59C]">
                                Connected · Saves to Download/Duetoo
                              </p>
                            </div>
                            <span className="rounded-md bg-[#E7A15A]/15 px-2 py-0.5 text-[9px] font-semibold text-[#E7A15A]">
                              Files: On
                            </span>
                          </div>

                          <div className="mt-2 grid grid-cols-2 gap-1.5">
                            {[
                              { name: "Architecture_Deck_v3.pdf", size: "18.4 MB" },
                              { name: "UI_Prototype_4K.png", size: "6.2 MB" },
                            ].map((f) => (
                              <button
                                key={f.name}
                                type="button"
                                onClick={() => sendFileMacToTablet(f.name)}
                                className="flex items-center gap-1.5 rounded-lg border border-dashed border-white/15 bg-[#101114] p-2 text-left hover:border-[#E7A15A]"
                              >
                                <FileText className="h-3.5 w-3.5 shrink-0 text-[#E7A15A]" />
                                <div className="min-w-0">
                                  <p className="truncate text-[10px] font-medium text-[#F4F1EA]">
                                    {f.name}
                                  </p>
                                  <p className="text-[8px] text-[#A8A59C]">
                                    Click to send · {f.size}
                                  </p>
                                </div>
                              </button>
                            ))}
                          </div>

                          {transferProgress !== null && (
                            <div className="mt-2.5 rounded-lg bg-[#101114] px-2.5 py-1.5">
                              <div className="flex items-center justify-between text-[9px]">
                                <span className="truncate font-medium text-[#F4F1EA]">
                                  {lastSentFile}
                                </span>
                                <span className="text-[#E7A15A]">
                                  {transferProgress === 100
                                    ? "Delivered ✓"
                                    : `${transferProgress}%`}
                                </span>
                              </div>
                              <div className="mt-1 h-1 w-full overflow-hidden rounded-full bg-white/10">
                                <div
                                  style={{ width: `${transferProgress}%` }}
                                  className="h-full rounded-full bg-[#E7A15A] transition-all duration-200"
                                />
                              </div>
                            </div>
                          )}
                        </div>

                        {/* Authentic `IncomingFilePrompt.swift` when Tablet sends to Mac */}
                        {incomingOnMac ? (
                          <div className="rounded-xl border border-[#E7A15A]/45 bg-[#17191E] p-2.5 shadow-lg">
                            <div className="flex items-center justify-between gap-2">
                              <div className="min-w-0">
                                <p className="truncate text-[10px] font-semibold text-[#F4F1EA]">
                                  &ldquo;MatePad 11&rdquo; wants to send Sketch_Notes.pdf
                                </p>
                                <p className="text-[9px] text-[#F0C88C]">
                                  4.8 MB → ~/Downloads/Duetoo
                                </p>
                              </div>
                              {incomingAccepted ? (
                                <span className="shrink-0 rounded-lg bg-[#34D399]/15 px-2 py-1 text-[9px] font-semibold text-[#34D399]">
                                  Saved ✓
                                </span>
                              ) : (
                                <div className="flex shrink-0 items-center gap-1">
                                  <button
                                    type="button"
                                    onClick={() => setIncomingOnMac(false)}
                                    className="rounded-lg border border-[#343846] px-2 py-1 text-[9px] text-[#E7A15A]"
                                  >
                                    Decline
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => setIncomingAccepted(true)}
                                    className="rounded-lg bg-[#E7A15A] px-2 py-1 text-[9px] font-semibold text-[#1A1208]"
                                  >
                                    Accept
                                  </button>
                                </div>
                              )}
                            </div>
                          </div>
                        ) : (
                          <p className="text-[9px] text-[#A8A59C]">
                            Recent transfers save automatically to{" "}
                            <span className="text-[#F4F1EA]">~/Downloads/Duetoo</span>
                          </p>
                        )}
                      </div>
                    )}

                    {/* Real `PairingPanel.swift` QR + 6-Digit OTP Modal Overlay */}
                    <AnimatePresence>
                      {pairingModalOpen && (
                        <motion.div
                          initial={{ opacity: 0 }}
                          animate={{ opacity: 1 }}
                          exit={{ opacity: 0 }}
                          className="absolute inset-0 z-20 flex items-center justify-center bg-[#101114]/92 p-3 backdrop-blur-sm"
                        >
                          <div className="w-full max-w-[240px] rounded-2xl border border-white/15 bg-[#17191E] p-3.5 text-center shadow-2xl">
                            <div className="flex items-center justify-between">
                              <span className="text-[11px] font-semibold text-[#F4F1EA]">
                                Pair Android Tablet
                              </span>
                              <button
                                type="button"
                                onClick={() => setPairingModalOpen(false)}
                                className="text-[#A8A59C] hover:text-[#F4F1EA]"
                              >
                                <X className="h-3.5 w-3.5" />
                              </button>
                            </div>
                            <div className="mx-auto mt-2.5 flex h-16 w-16 items-center justify-center rounded-xl bg-[#F4F1EA] text-[#101114]">
                              <QrCode className="h-12 w-12" />
                            </div>
                            <p className="mt-2 font-mono text-base font-bold tracking-widest text-[#F4F1EA]">
                              482 915
                            </p>
                            <p className="mt-0.5 text-[9px] text-[#A8A59C]">
                              Scan offline QR or enter 6-digit code on tablet
                            </p>
                          </div>
                        </motion.div>
                      )}
                    </AnimatePresence>
                  </div>
                </div>
              </div>

              {/* MacBook Aluminum Lip */}
              <div className="mx-auto h-1.5 w-[94%] rounded-b-xl bg-gradient-to-r from-[#202227] via-[#F4F1EA]/20 to-[#202227]" />
            </div>

            {/* ============================================================== */}
            {/* FIBER-OPTIC CREAM-TO-COPPER CONNECTION ARC                      */}
            {/* ============================================================== */}
            <div className="flex flex-col items-center justify-center py-1">
              <LinkArc rtl={rtl} pulseKey={pulseCount} active={isStreaming} />
            </div>

            {/* ============================================================== */}
            {/* DEVICE 2: REAL ANDROID TABLET (`activity_main` & `display`)    */}
            {/* ============================================================== */}
            <div>
              <div className="mb-2 flex items-center justify-between text-xs text-[#A7A6A3]">
                <span className="inline-flex items-center gap-1.5 font-medium text-[#F4F1EA]">
                  <Tablet className="h-3.5 w-3.5 text-[#E7A15A]" />
                  <span>{dict.demo.tabletLabel}</span>
                </span>
                <button
                  type="button"
                  onClick={() => setTabletOverlayVisible((v) => !v)}
                  className="text-[11px] text-[#E7A15A] hover:underline"
                >
                  {tabletOverlayVisible ? "Hide 3-Finger HUD" : "Show 3-Finger HUD"}
                </button>
              </div>

              <div
                dir="ltr"
                className="relative flex min-h-[346px] flex-col justify-between overflow-hidden rounded-[1.4rem] border-2 border-[#F4F1EA]/15 bg-[#101114] p-3.5 shadow-2xl"
              >
                {/* WHEN DISCONNECTED: REAL `activity_main.xml` ANDROID HOME UI */}
                {!isStreaming ? (
                  <div className="my-auto space-y-2.5">
                    <BrandLogo variant="compact" imgClassName="h-6 w-auto" />
                    <p className="text-[11px] leading-snug text-[#A8A59C]">
                      Your host desktop, on the glass in your hands. One desk, two
                      surfaces.
                    </p>

                    {/* `connectPanel` (`#1C1F27` / `#343846`) */}
                    <div className="rounded-2xl border border-[#343846] bg-[#1C1F27] p-3">
                      <p className="text-xs font-semibold text-[#F4F1EA]">
                        Find a host
                      </p>
                      <div className="mt-2 rounded-xl border border-[#343846] bg-[#101114] px-2.5 py-1.5 text-[11px] text-[#F4F1EA]">
                        192.168.1.100:7100
                      </div>
                      <button
                        type="button"
                        onClick={() => {
                          setIsStreaming(true);
                          setPulseCount((c) => c + 1);
                        }}
                        className="mt-2 w-full rounded-xl bg-[#E7A15A] py-2 text-xs font-semibold text-[#1A1208] hover:brightness-105"
                      >
                        Connect
                      </button>
                      <div className="mt-2 flex items-center justify-around text-[10px] font-medium text-[#A8A59C]">
                        <button
                          type="button"
                          onClick={() => setIsStreaming(true)}
                          className="text-[#F4F1EA] hover:text-[#E7A15A]"
                        >
                          Auto Discover
                        </button>
                        <button
                          type="button"
                          onClick={() => {
                            setIsStreaming(true);
                            setPairingModalOpen(true);
                          }}
                          className="hover:text-[#F4F1EA]"
                        >
                          Scan QR Code
                        </button>
                      </div>
                      <div className="mt-2 border-t border-[#343846] pt-2 text-[10px]">
                        <span className="font-semibold text-[#F4F1EA]">
                          Saved hosts:{" "}
                        </span>
                        <span className="text-[#34D399]">
                          MacBook Pro (Saved)
                        </span>
                      </div>
                    </div>
                  </div>
                ) : (
                  /* WHEN CONNECTED: REAL `activity_display.xml` STREAMING SURFACE */
                  <>
                    {/* Top Bar + Floating `activity_display.xml` 3-Finger Chips */}
                    <div className="flex items-start justify-between gap-2">
                      <span className="text-[10px] font-medium text-[#A8A59C]">
                        MatePad 11 · 2560×1600
                      </span>

                      {tabletOverlayVisible && (
                        <div className="flex flex-wrap justify-end gap-1">
                          <button
                            type="button"
                            onClick={() =>
                              setDisplayMode((m) =>
                                m === "Extend" ? "Mirror" : "Extend"
                              )
                            }
                            className="rounded-full border border-white/15 bg-black/70 px-2.5 py-0.5 text-[10px] font-medium text-[#F4F1EA]"
                          >
                            {displayMode === "Extend"
                              ? "Extended display"
                              : "Mirroring"}
                          </button>
                          <button
                            type="button"
                            onClick={() => selectMode("reverse")}
                            className={cn(
                              "rounded-full border px-2.5 py-0.5 text-[10px] font-medium",
                              mode === "reverse"
                                ? "border-[#E7A15A] bg-[#E7A15A]/20 text-[#E7A15A]"
                                : "border-white/15 bg-black/70 text-[#F4F1EA]"
                            )}
                          >
                            {mode === "reverse" ? "Sharing" : "Share this screen"}
                          </button>
                        </div>
                      )}
                    </div>

                    {/* Main Tablet Viewport Content by Active Mode */}
                    <div className="my-auto py-2">
                      {mode === "extend" && (
                        <AnimatePresence mode="wait">
                          {displayMode === "Mirror" ? (
                            <motion.div
                              key="mirror-surface"
                              initial={{ opacity: 0 }}
                              animate={{ opacity: 1 }}
                              exit={{ opacity: 0 }}
                              className="rounded-xl border border-[#E7A15A]/35 bg-[#17191E] p-3"
                            >
                              <div className="flex items-center justify-between text-[10px]">
                                <span className="font-semibold text-[#F4F1EA]">
                                  Mirroring MacBook Pro
                                </span>
                                <span className="text-[#E7A15A]">60 FPS</span>
                              </div>
                              <p className="mt-1.5 text-[11px] text-[#A8A59C]">
                                Showing live replica of your main macOS display with
                                full touch &amp; pinch input.
                              </p>
                            </motion.div>
                          ) : codeWindowOnTablet ? (
                            <motion.div
                              key="extended-code"
                              initial={
                                prefersReducedMotion
                                  ? { opacity: 0 }
                                  : { opacity: 0, x: -24 }
                              }
                              animate={{ opacity: 1, x: 0 }}
                              exit={
                                prefersReducedMotion
                                  ? { opacity: 0 }
                                  : { opacity: 0, x: -24 }
                              }
                              transition={{ duration: 0.26 }}
                              className="rounded-xl border border-[#E7A15A]/45 bg-[#131519] p-3 shadow-copper-glow"
                            >
                              <div className="flex items-center justify-between border-b border-white/[0.07] pb-1.5">
                                <div className="flex items-center gap-1.5">
                                  <span className="h-2 w-2 rounded-full bg-[#FF5F57]" />
                                  <span className="h-2 w-2 rounded-full bg-[#FEBC2E]" />
                                  <span className="h-2 w-2 rounded-full bg-[#28C840]" />
                                  <span className="ml-1 font-mono text-[10px] text-[#F4F1EA]">
                                    DisplayPipelineHub.swift — Xcode
                                  </span>
                                </div>
                                <span className="rounded bg-[#E7A15A]/15 px-1.5 py-0.5 text-[9px] font-semibold text-[#E7A15A]">
                                  HiDPI
                                </span>
                              </div>

                              <pre className="mt-2 overflow-hidden font-mono text-[10px] leading-relaxed text-[#F4F1EA]/90">
                                <code>
                                  <span className="text-[#E7A15A]">let</span> stream ={" "}
                                  <span className="text-[#F0C88C]">VirtualDisplay</span>(
                                  {"\n"}  width: <span className="text-[#34D399]">2560</span>,
                                  height: <span className="text-[#34D399]">1600</span>,
                                  {"\n"}  fps: <span className="text-[#34D399]">60</span>,
                                  hiDPI: <span className="text-[#E7A15A]">true</span>
                                  {"\n"})
                                </code>
                              </pre>

                              <div className="mt-2 flex items-center justify-between text-[10px] text-[#A8A59C]">
                                <span className="inline-flex items-center gap-1 text-[#F4F1EA]">
                                  <MousePointer2 className="h-3 w-3 fill-[#F4F1EA] text-[#101114]" />
                                  <span>Mac cursor &amp; touch active</span>
                                </span>
                                <button
                                  type="button"
                                  onClick={() => setCodeWindowOnTablet(false)}
                                  className="inline-flex items-center gap-1 text-[#E7A15A] hover:underline"
                                >
                                  <ArrowLeftRight className="h-3 w-3" />
                                  <span>Send back to Mac</span>
                                </button>
                              </div>
                            </motion.div>
                          ) : (
                            <motion.button
                              key="extended-desktop-empty"
                              type="button"
                              onClick={() => setCodeWindowOnTablet(true)}
                              initial={{ opacity: 0 }}
                              animate={{ opacity: 1 }}
                              exit={{ opacity: 0 }}
                              className="w-full rounded-xl border border-dashed border-white/15 bg-[#17191E]/60 p-5 text-center text-xs text-[#A8A59C] hover:border-[#E7A15A]/45 hover:text-[#F4F1EA]"
                            >
                              Extended macOS Desktop Ready — Click to drag Xcode window
                              here
                            </motion.button>
                          )}
                        </AnimatePresence>
                      )}

                      {mode === "reverse" && (
                        <div className="rounded-xl border border-[#343846] bg-[#1C1F27] p-3">
                          <div className="flex items-center justify-between border-b border-white/[0.07] pb-1.5 text-[10px]">
                            <span className="inline-flex items-center gap-1.5 font-semibold text-[#F4F1EA]">
                              <Smartphone className="h-3.5 w-3.5 text-[#E7A15A]" />
                              <span>Sharing this screen with MacBook Pro</span>
                            </span>
                            <span className="text-[#34D399]">Live</span>
                          </div>

                          <div className="mt-2 space-y-1">
                            {chatMessages.map((msg, i) => (
                              <div
                                key={`${msg}-${i}`}
                                className="rounded-lg bg-[#101114] px-2.5 py-1.5 text-[11px] text-[#F4F1EA]"
                              >
                                {msg}
                              </div>
                            ))}
                          </div>
                        </div>
                      )}

                      {mode === "filedrop" && (
                        <div className="rounded-xl border border-[#E7A15A]/45 bg-[#1C1F27] p-3 shadow-copper-glow">
                          <div className="flex items-start gap-2.5">
                            <span className="mt-0.5 flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-[#34D399]/20 text-[#34D399]">
                              <Check className="h-3.5 w-3.5" />
                            </span>
                            <div className="min-w-0 flex-1">
                              <p className="text-xs font-semibold text-[#F4F1EA]">
                                Received files · SHA-256 Verified
                              </p>
                              <p className="truncate text-[11px] font-medium text-[#E7A15A]">
                                {lastSentFile}
                              </p>
                              <p className="mt-0.5 text-[10px] text-[#A8A59C]">
                                Saved to Downloads/Duetoo
                              </p>
                              <div className="mt-2 flex items-center gap-2 text-[10px] font-semibold text-[#E7A15A]">
                                <span>Open</span>
                                <span className="text-[#343846]">·</span>
                                <span>Share</span>
                              </div>
                            </div>
                          </div>
                        </div>
                      )}
                    </div>

                    {/* Real `statusOverlay` Bottom Bar from `activity_display.xml` + Android Gesture Pill */}
                    <div>
                      {tabletOverlayVisible && (
                        <div className="mb-2 flex items-center justify-between rounded-xl bg-black/65 px-3 py-1.5 text-[10px]">
                          <span className="font-medium text-[#34D399]">
                            ● Connected
                          </span>
                          <div className="flex items-center gap-3 font-semibold">
                            <button
                              type="button"
                              onClick={triggerTabletToMacOffer}
                              className="inline-flex items-center gap-1 text-[#E7A15A] hover:underline"
                            >
                              <Upload className="h-3 w-3" />
                              <span>Send file</span>
                            </button>
                            <button
                              type="button"
                              onClick={() => setIsStreaming(false)}
                              className="text-[#A8A59C] hover:text-[#F4F1EA]"
                            >
                              Disconnect
                            </button>
                          </div>
                        </div>
                      )}
                      <div className="flex justify-center">
                        <span
                          aria-hidden="true"
                          className="h-1 w-20 rounded-full bg-[#F4F1EA]/35"
                        />
                      </div>
                    </div>
                  </>
                )}
              </div>
            </div>
          </div>

          {/* Bottom Bilingual Explanation & Quick Trigger */}
          <div className="mt-5 flex flex-col items-start justify-between gap-4 rounded-2xl border border-[#F4F1EA]/[0.07] bg-[#101114]/80 p-4 sm:flex-row sm:items-center">
            <div>
              <p className="text-xs font-semibold text-[#E7A15A]">
                {activeModeCopy.activeStateLabel}
              </p>
              <p className="mt-1 text-xs sm:text-sm text-[#A7A6A3]">
                {activeModeCopy.caption}
              </p>
            </div>
            <CopperButton
              variant="ghost"
              size="sm"
              onClick={triggerPrimaryAction}
              className="shrink-0 w-full sm:w-auto"
            >
              <span>{activeModeCopy.actionButton}</span>
            </CopperButton>
          </div>
        </div>
      </div>
    </section>
  );
}
