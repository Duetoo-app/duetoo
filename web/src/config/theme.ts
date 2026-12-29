export const duetooTheme = {
  colors: {
    canvas: "#101114",
    surface: "#1A1B1F",
    surfaceElevated: "#202227",
    surfaceSubtle: "#15161A",
    cream: "#F4F1EA",
    sand: "#F0C88C",
    copper: "#E7A15A",
    bronze: "#D4843E",
    textPrimary: "#F4F1EA",
    textSecondary: "#A7A6A3",
    textMuted: "#9A9AA1",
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
