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
    "bg-cta text-cta-text font-semibold shadow-copper-glow hover:brightness-105 active:scale-[0.99] border border-cream/20",
  ghost:
    "bg-surface/90 text-cream font-medium border border-cream/15 hover:border-cta/45 hover:bg-elevated",
  subtle:
    "bg-transparent text-muted font-medium border border-cream/10 hover:text-cream hover:border-cream/20",
};

const sizeStyles: Record<ButtonSize, string> = {
  sm: "px-3.5 py-2 text-body-min sm:text-sm rounded-full",
  md: "px-5 py-2.5 text-sm rounded-full",
  lg: "px-6 py-3.5 text-sm sm:text-base rounded-full",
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
    "inline-flex items-center justify-center gap-2 transition-all duration-200 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cta focus-visible:ring-offset-2 focus-visible:ring-offset-bg disabled:opacity-50 disabled:pointer-events-none select-none",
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
