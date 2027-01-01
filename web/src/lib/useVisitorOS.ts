"use client";

import { useEffect, useState } from "react";

export type VisitorOS = "macos" | "windows" | "android" | "ios" | "other";

function detectClientOS(): VisitorOS {
  if (typeof navigator === "undefined") return "macos";

  const ua = navigator.userAgent || "";
  const platform =
    (navigator as Navigator & { userAgentData?: { platform?: string } })
      .userAgentData?.platform ||
    navigator.platform ||
    "";

  const combined = `${platform} ${ua}`.toLowerCase();

  if (combined.includes("android")) return "android";
  if (
    combined.includes("iphone") ||
    combined.includes("ipad") ||
    combined.includes("ipod")
  ) {
    return "ios";
  }
  if (combined.includes("win")) return "windows";
  if (combined.includes("mac")) return "macos";

  return "other";
}

export function useVisitorOS(): VisitorOS {
  const [os, setOs] = useState<VisitorOS>("macos");

  useEffect(() => {
    setOs(detectClientOS());
  }, []);

  return os;
}
