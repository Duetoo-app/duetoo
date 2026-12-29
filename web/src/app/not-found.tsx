import Link from "next/link";
import { BrandLogo } from "@/components/ui/BrandLogo";

export default function NotFound() {
  return (
    <main className="flex min-h-screen flex-col items-center justify-center bg-[#101114] px-6 py-16 text-center text-[#F4F1EA]">
      <BrandLogo variant="lockup" />

      <p className="mt-8 font-mono text-sm font-semibold tracking-widest text-[#E7A15A]">
        404
      </p>

      <h1 className="mt-3 text-2xl font-semibold tracking-tight sm:text-3xl">
        Page not found
      </h1>
      <p
        dir="rtl"
        lang="ar"
        className="mt-2 font-arabic text-xl font-semibold text-[#F4F1EA]/90"
      >
        الصفحة مش موجودة
      </p>

      <p className="mt-4 max-w-md text-sm leading-relaxed text-[#A7A6A3]">
        The link you opened doesn&apos;t exist or moved. Jump back to the
        Duetoo home page or join the closed beta.
      </p>
      <p
        dir="rtl"
        lang="ar"
        className="mt-2 max-w-md font-arabic text-sm leading-relaxed text-[#A7A6A3]"
      >
        الرابط اللي فتحته مش موجود أو اتنقل. تقدر ترجع للصفحة الرئيسية أو
        تنضم للبيتا المغلقة.
      </p>

      <div className="mt-8 flex flex-wrap items-center justify-center gap-3">
        <Link
          href="/en"
          className="inline-flex items-center justify-center rounded-xl bg-[#E7A15A] px-5 py-2.5 text-sm font-semibold text-[#101114] transition-opacity hover:opacity-90"
        >
          Home (EN)
        </Link>
        <Link
          href="/ar"
          className="inline-flex items-center justify-center rounded-xl border border-[#F4F1EA]/15 bg-[#1A1B1F] px-5 py-2.5 font-arabic text-sm font-semibold text-[#F4F1EA] transition-colors hover:border-[#E7A15A]/50"
        >
          الرئيسية (AR)
        </Link>
        <Link
          href="/beta?lang=en"
          className="inline-flex items-center justify-center rounded-xl border border-[#F4F1EA]/15 bg-[#1A1B1F] px-5 py-2.5 text-sm font-medium text-[#A7A6A3] transition-colors hover:text-[#F4F1EA]"
        >
          Join the beta
        </Link>
      </div>
    </main>
  );
}
