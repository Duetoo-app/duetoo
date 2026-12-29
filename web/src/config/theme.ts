/**
 * duetoo visual identity tokens.
 * Brand core kept: bg #101114, surface #1A1B1F, cream #F4F1EA, copper #E7A15A,
 * cream→copper gradient, linked-display emblem, lowercase wordmark.
 */
export const duetooTheme = {
  colors: {
    bg: "#101114",
    surface: "#1A1B1F",
    elevated: "#24252A",
    text: "#F4F1EA",
    secondary: "#B8B4AC",
    muted: "#9C9891",
    cta: "#E7A15A",
    ctaText: "#17120D",
    info: "#6FB7C2",
    success: "#7CC79A",
    lightBand: "#F4F1EA",
    lightText: "#17181C",
    lightSecondary: "#5C5850",
    copperOnLight: "#9A5420",
    // Legacy aliases kept for any remaining references
    canvas: "#101114",
    cream: "#F4F1EA",
    sand: "#F0C88C",
    copper: "#E7A15A",
    bronze: "#D4843E",
    textPrimary: "#F4F1EA",
    textSecondary: "#B8B4AC",
    textMuted: "#9C9891",
    surfaceElevated: "#24252A",
    surfaceSubtle: "#15161A",
    borderHairline: "rgba(244, 241, 234, 0.08)",
    borderStrong: "rgba(244, 241, 234, 0.15)",
    borderCopper: "rgba(231, 161, 90, 0.32)",
  },
  gradients: {
    accent: "linear-gradient(135deg, #F4F1EA 0%, #E7A15A 100%)",
    emblemLink: "linear-gradient(90deg, #F4F1EA 0%, #F0C88C 45%, #E7A15A 100%)",
    ambientGlow:
      "radial-gradient(60% 50% at 50% 0%, rgba(231, 161, 90, 0.11) 0%, rgba(16, 17, 20, 0) 100%)",
  },
} as const;

export type DuetooTheme = typeof duetooTheme;

/**
 * Feature flags for visitor-facing content that is not ready yet.
 * Hide rather than invent placeholders.
 */
export const contentFlags = {
  showMakerAndProof: false,
  showGalleryRecordingTodo: false,
  showFooterSupportTodo: false,
  showLegalDraftTodos: true,
} as const;
