import { NextResponse } from "next/server";
import { siteConfig } from "@/config/site";

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const ALLOWED_TABLETS = new Set([
  "huawei_matepad",
  "samsung_galaxy_tab",
  "xiaomi_redmi_pad",
  "lenovo_tab",
  "other_android",
]);

export async function POST(request: Request) {
  try {
    const body = (await request.json()) as Record<string, unknown>;
    const rawEmail = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
    const rawTablet = typeof body.tabletBrand === "string" ? body.tabletBrand.trim() : "other_android";
    const locale = body.locale === "ar" ? "ar" : "en";
    const plan = body.plan === "standard" ? "standard" : "pro";
    const priceUsd =
      typeof body.priceUsd === "number" && Number.isFinite(body.priceUsd)
        ? body.priceUsd
        : plan === "standard"
          ? 29
          : 19;
    const source =
      typeof body.source === "string" ? body.source.slice(0, 64) : "waitlist";

    if (!rawEmail || rawEmail.length > 254 || !EMAIL_REGEX.test(rawEmail)) {
      return NextResponse.json(
        { ok: false, error: "Invalid email address" },
        { status: 400 }
      );
    }

    const tabletBrand = ALLOWED_TABLETS.has(rawTablet) ? rawTablet : "other_android";

    const payload = {
      type: "duetoo_waitlist",
      email: rawEmail,
      tabletBrand,
      plan,
      priceUsd,
      locale,
      source,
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
        console.warn("[duetoo/waitlist] Webhook forward warning:", webhookErr);
      } finally {
        clearTimeout(timer);
      }
    } else {
      console.info("[duetoo/waitlist] Captured signup:", JSON.stringify(payload));
    }

    return NextResponse.json({ ok: true });
  } catch {
    return NextResponse.json(
      { ok: false, error: "Invalid request payload" },
      { status: 400 }
    );
  }
}
