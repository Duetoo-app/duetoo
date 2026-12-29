import { cn } from "@/lib/utils";

interface PriceTagProps {
  amount: number;
  currency?: string;
  className?: string;
}

/**
 * Wraps prices in `<bdi dir="ltr">` so Arabic RTL pages always display `$19`,
 * `$29`, `$59` instead of reversing the currency symbol to `19$`.
 */
export function PriceTag({ amount, currency = "$", className }: PriceTagProps) {
  return (
    <bdi dir="ltr" className={cn("tabular-nums", className)}>
      {currency}
      {amount}
    </bdi>
  );
}

/**
 * Renders text replacing `$123` price tokens with `<bdi dir="ltr">$123</bdi>`
 * so inline prices inside Arabic sentences never flip direction.
 */
export function formatInlinePrices(text: string): Array<string | { price: string; key: number }> {
  const parts = text.split(/(\$\d+(?:\.\d+)?)/g);
  return parts.map((part, idx) =>
    /^\$\d+(?:\.\d+)?$/.test(part) ? { price: part, key: idx } : part
  );
}

export function BilingualText({ text }: { text: string }) {
  const tokens = formatInlinePrices(text);
  return (
    <>
      {tokens.map((tok, i) =>
        typeof tok === "string" ? (
          <span key={i}>{tok}</span>
        ) : (
          <bdi key={tok.key} dir="ltr" className="tabular-nums">
            {tok.price}
          </bdi>
        )
      )}
    </>
  );
}
