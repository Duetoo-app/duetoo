import Link from "next/link";
import { BrandLogo } from "@/components/ui/BrandLogo";

export default function NotFound() {
  return (
    <main className="flex min-h-screen flex-col items-center justify-center bg-bg px-6 py-16 text-center text-cream">
      <BrandLogo variant="lockup" />

      <p className="mt-8 font-mono text-sm font-semibold tracking-widest text-cta">
        404
      </p>

      <h1 className="mt-3 text-2xl font-semibold tracking-tight sm:text-3xl">
        Page not found
      </h1>
      <p
        dir="rtl"
        lang="ar"
        className="mt-2 font-arabic text-xl font-semibold text-cream/90"
      >
        الصفحة مش موجودة
      </p>

      <p className="mt-4 max-w-md text-sm leading-relaxed text-muted">
        The link you opened doesn&apos;t exist or moved. Jump back to the
        Duetoo home page or join the closed beta.
      </p>
      <p
        dir="rtl"
        lang="ar"
        className="mt-2 max-w-md font-arabic text-sm leading-relaxed text-muted"
      >
        الرابط اللي فتحته مش موجود أو اتنقل. تقدر ترجع للصفحة الرئيسية أو
        تنضم للبيتا المغلقة.
      </p>

      <div className="mt-8 flex flex-wrap items-center justify-center gap-3">
        <Link
          href="/en"
          className="inline-flex items-center justify-center rounded-xl bg-cta px-5 py-2.5 text-sm font-semibold text-cta-text transition-opacity hover:opacity-90"
        >
          Home (EN)
        </Link>
        <Link
          href="/ar"
          className="inline-flex items-center justify-center rounded-xl border border-cream/15 bg-surface px-5 py-2.5 font-arabic text-sm font-semibold text-cream transition-colors hover:border-cta/50"
        >
          الرئيسية (AR)
        </Link>
        <Link
          href="/beta?lang=en"
          className="inline-flex items-center justify-center rounded-xl border border-cream/15 bg-surface px-5 py-2.5 text-sm font-medium text-muted transition-colors hover:text-cream"
        >
          Join the beta
        </Link>
      </div>
    </main>
  );
}
