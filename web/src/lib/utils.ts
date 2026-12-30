export type Locale = "en" | "ar";

export function isRtl(locale: Locale): boolean {
  return locale === "ar";
}

export function getDirection(locale: Locale): "rtl" | "ltr" {
  return locale === "ar" ? "rtl" : "ltr";
}

export function cn(...classes: Array<string | false | null | undefined>): string {
  return classes.filter(Boolean).join(" ");
}

/**
 * Strips whitespace and rejects placeholder values so unset optional env vars
 * always normalize to an empty string "".
 */
export function cleanEnvString(value: string | undefined): string {
  if (!value) return "";
  const trimmed = value.trim();
  if (
    !trimmed ||
    trimmed.startsWith("[") ||
    trimmed.includes("YOUR_") ||
    trimmed.includes("INSERT_")
  ) {
    return "";
  }
  return trimmed;
}

/**
 * Normalizes a WhatsApp phone input to digits only (international format without +).
 */
export function cleanPhoneDigits(value: string | undefined): string {
  const cleaned = cleanEnvString(value).replace(/[^\d]/g, "");
  return cleaned.length >= 8 ? cleaned : "";
}

/**
 * Builds a pre-filled WhatsApp wa.me link when a valid number is configured.
 * Returns "" if no number is configured so callers can gracefully hide the button.
 */
export function buildWhatsAppUrl(phoneDigits: string, message?: string): string {
  const digits = cleanPhoneDigits(phoneDigits);
  if (!digits) return "";
  const base = `https://wa.me/${digits}`;
  if (!message) return base;
  return `${base}?text=${encodeURIComponent(message)}`;
}

/**
 * Parses a non-negative integer env var safely within bounds.
 */
export function parseBoundedInt(
  value: string | undefined,
  fallback: number,
  min: number,
  max: number
): number {
  if (!value) return fallback;
  const parsed = Number.parseInt(value.trim(), 10);
  if (Number.isNaN(parsed)) return fallback;
  return Math.min(max, Math.max(min, parsed));
}
