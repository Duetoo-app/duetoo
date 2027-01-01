import { NextRequest, NextResponse } from "next/server";
import { siteConfig } from "@/config/site";

export const runtime = "edge";

async function trackDownloadEvent(
  req: NextRequest,
  platform: "mac" | "android",
  targetUrl: string
) {
  const apiKey =
    process.env.POSTHOG_API_KEY || process.env.NEXT_PUBLIC_POSTHOG_KEY;
  if (!apiKey) return;

  const host = (
    process.env.NEXT_PUBLIC_POSTHOG_HOST || "https://us.i.posthog.com"
  ).replace(/\/$/, "");

  const url = new URL(req.url);
  const referer = req.headers.get("referer") || "";
  const userAgent = req.headers.get("user-agent") || "";
  const country = req.headers.get("x-vercel-ip-country") || "";

  try {
    await fetch(`${host}/capture/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        api_key: apiKey,
        event: "download_started",
        distinct_id: `anon_${crypto.randomUUID()}`,
        properties: {
          platform,
          app_version: siteConfig.versions.appVersion,
          target_url: targetUrl,
          utm_source: url.searchParams.get("utm_source") || undefined,
          utm_medium: url.searchParams.get("utm_medium") || undefined,
          utm_campaign: url.searchParams.get("utm_campaign") || undefined,
          referer: referer || undefined,
          user_agent: userAgent || undefined,
          country: country || undefined,
        },
      }),
    });
  } catch {
    // Never block a user's download if analytics fails
  }
}

export async function GET(
  req: NextRequest,
  context: { params: Promise<{ platform: string }> }
) {
  const { platform } = await context.params;
  const normalized = platform.toLowerCase();

  if (normalized === "mac" || normalized === "macos") {
    const target = siteConfig.links.macDmgUrl;
    await trackDownloadEvent(req, "mac", target);
    return NextResponse.redirect(target, {
      status: 302,
      headers: { "Cache-Control": "no-store" },
    });
  }

  if (normalized === "android" || normalized === "apk") {
    const apkUrl = siteConfig.links.androidApkUrl;
    const target = apkUrl || new URL("/beta", req.url).toString();
    await trackDownloadEvent(req, "android", target);
    return NextResponse.redirect(target, {
      status: 302,
      headers: { "Cache-Control": "no-store" },
    });
  }

  return NextResponse.json({ error: "Unsupported platform" }, { status: 404 });
}
