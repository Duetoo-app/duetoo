"use client";

import { motion, useReducedMotion } from "framer-motion";
import { cn } from "@/lib/utils";

interface LinkArcProps {
  rtl?: boolean;
  pulseKey?: number | string;
  active?: boolean;
  className?: string;
}

/**
 * Fiber-optic cream-to-copper connection beam (#F4F1EA -> #E7A15A)
 * linking the MacBook host and Android tablet guest.
 * Respects RTL direction and prefers-reduced-motion.
 */
export function LinkArc({
  rtl = false,
  pulseKey = 0,
  active = true,
  className,
}: LinkArcProps) {
  const prefersReducedMotion = useReducedMotion();

  return (
    <div
      aria-hidden="true"
      className={cn(
        "relative flex items-center justify-center",
        rtl && "-scale-x-100",
        className
      )}
    >
      <svg
        viewBox="0 0 140 56"
        fill="none"
        className="h-12 w-24 sm:h-14 sm:w-32 overflow-visible"
      >
        <defs>
          <linearGradient id="duetoo-fiber-grad" x1="6" y1="28" x2="134" y2="28" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stopColor="#F4F1EA" />
            <stop offset="48%" stopColor="#F0C88C" />
            <stop offset="100%" stopColor="#E7A15A" />
          </linearGradient>
          <radialGradient id="duetoo-node-glow" cx="50%" cy="50%" r="50%">
            <stop offset="0%" stopColor="#E7A15A" stopOpacity="0.45" />
            <stop offset="100%" stopColor="#E7A15A" stopOpacity="0" />
          </radialGradient>
        </defs>

        {/* Soft ambient halo */}
        <path
          d="M 8 34 Q 70 6 132 34"
          stroke="url(#duetoo-fiber-grad)"
          strokeOpacity={active ? 0.18 : 0.08}
          strokeWidth="7"
          strokeLinecap="round"
        />

        {/* Core fiber-optic arc */}
        <path
          d="M 8 34 Q 70 6 132 34"
          stroke="url(#duetoo-fiber-grad)"
          strokeWidth="2.25"
          strokeLinecap="round"
        />

        {/* Endpoints */}
        <circle cx="8" cy="34" r="8" fill="url(#duetoo-node-glow)" />
        <circle cx="8" cy="34" r="3" fill="#F4F1EA" />
        <circle cx="132" cy="34" r="9" fill="url(#duetoo-node-glow)" />
        <circle cx="132" cy="34" r="3.2" fill="#E7A15A" />

        {/* Animated photon packet along the arc */}
        {!prefersReducedMotion && active && (
          <motion.circle
            key={pulseKey}
            r="3.5"
            fill="#F4F1EA"
            initial={{ cx: 8, cy: 34, opacity: 0 }}
            animate={{
              cx: [8, 70, 132],
              cy: [34, 20, 34],
              opacity: [0, 1, 0],
            }}
            transition={{
              duration: 1.8,
              repeat: Infinity,
              ease: "easeInOut",
            }}
          />
        )}
      </svg>
    </div>
  );
}
