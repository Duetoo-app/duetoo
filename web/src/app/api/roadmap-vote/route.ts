import { NextResponse } from "next/server";
import { siteConfig } from "@/config/site";

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const ALLOWED_PLATFORMS = new Set(["windows_host", "ipados_guest"]);

export async function POST(request: Request) {
  try {
    const body = (await request.json()) as Record<string, unknown>;
    const platform = typeof body.platform === "string" ? body.platform.trim() : "";
    const rawEmail = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
    const locale = body.locale === "ar" ? "ar" : "en";

    if (!ALLOWED_PLATFORMS.has(platform)) {
      return NextResponse.json(
        { ok: false, error: "Invalid roadmap platform option" },
        { status: 400 }
      );
    }

    if (rawEmail && (rawEmail.length > 254 || !EMAIL_REGEX.test(rawEmail))) {
      return NextResponse.json(
        { ok: false, error: "Invalid optional email address" },
        { status: 400 }
      );
    }

    const payload = {
      type: "duetoo_roadmap_vote",
      platform,
      email: rawEmail || null,
      locale,
      timestamp: new Date().toISOString(),
    };

    const webhookUrl =
      process.env.WAITLIST_WEBHOOK_URL?.trim() ||
      siteConfig.links.waitlistWebhookUrl;

    if (webhookUrl) {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 5000);
      try {
        await fetch(webhookUrl, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
          signal: controller.signal,
        });
      } catch (webhookErr) {
        console.warn("[duetoo/roadmap-vote] Webhook forward warning:", webhookErr);
      } finally {
        clearTimeout(timer);
      }
    } else {
      console.info("[duetoo/roadmap-vote] Recorded vote:", JSON.stringify(payload));
    }

    return NextResponse.json({ ok: true });
  } catch {
    return NextResponse.json(
      { ok: false, error: "Invalid request payload" },
      { status: 400 }
    );
  }
}
