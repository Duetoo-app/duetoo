import Link from "next/link";
import type { ButtonHTMLAttributes, ReactNode } from "react";
import { cn } from "@/lib/utils";

type ButtonVariant = "primary" | "ghost" | "subtle";
type ButtonSize = "sm" | "md" | "lg";

interface BaseProps {
  children: ReactNode;
  variant?: ButtonVariant;
  size?: ButtonSize;
  className?: string;
  fullWidth?: boolean;
}

type ButtonAsButton = BaseProps &
  ButtonHTMLAttributes<HTMLButtonElement> & {
    href?: undefined;
    external?: undefined;
  };

type ButtonAsLink = BaseProps & {
  href: string;
  external?: boolean;
  onClick?: () => void;
};

export type CopperButtonProps = ButtonAsButton | ButtonAsLink;

const variantStyles: Record<ButtonVariant, string> = {
  primary:
    "bg-copper-cta text-[#101114] font-semibold shadow-copper-glow hover:brightness-105 active:scale-[0.99] border border-[#F4F1EA]/25",
  ghost:
    "bg-[#1A1B1F]/90 text-[#F4F1EA] font-medium border border-[#F4F1EA]/12 hover:border-[#E7A15A]/45 hover:bg-[#202227]",
  subtle:
    "bg-transparent text-[#A7A6A3] font-medium border border-[#F4F1EA]/10 hover:text-[#F4F1EA] hover:border-[#F4F1EA]/20",
};

const sizeStyles: Record<ButtonSize, string> = {
  sm: "px-3.5 py-2 text-xs sm:text-sm rounded-xl",
  md: "px-5 py-2.5 text-sm rounded-xl",
  lg: "px-6 py-3.5 text-sm sm:text-base rounded-2xl",
};

export function CopperButton(props: CopperButtonProps) {
  const {
    children,
    variant = "primary",
    size = "md",
    className,
    fullWidth = false,
  } = props;

  const classes = cn(
    "inline-flex items-center justify-center gap-2 transition-all duration-200 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A] focus-visible:ring-offset-2 focus-visible:ring-offset-[#101114] disabled:opacity-50 disabled:pointer-events-none select-none",
    variantStyles[variant],
    sizeStyles[size],
    fullWidth && "w-full",
    className
  );

  if ("href" in props && props.href) {
    if (props.external) {
      return (
        <a
          href={props.href}
          target="_blank"
          rel="noopener noreferrer"
          onClick={props.onClick}
          className={classes}
        >
          {children}
        </a>
      );
    }
    return (
      <Link href={props.href} onClick={props.onClick} className={classes}>
        {children}
      </Link>
    );
  }

  const {
    variant: _v,
    size: _s,
    fullWidth: _fw,
    className: _cn,
    children: _ch,
    ...buttonRest
  } = props as ButtonAsButton;

  return (
    <button type={buttonRest.type ?? "button"} className={classes} {...buttonRest}>
      {children}
    </button>
  );
}
