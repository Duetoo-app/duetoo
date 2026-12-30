import { AuthPageClient } from "@/components/sections/AuthPageClient";

interface AuthPageProps {
  searchParams: Promise<{
    lang?: string;
    host_id?: string;
    redirect?: string;
  }>;
}

export default async function AuthPage({ searchParams }: AuthPageProps) {
  const params = await searchParams;
  const initialLang = params.lang === "ar" ? "ar" : "en";
  const hostId = typeof params.host_id === "string" ? params.host_id : "";
  const redirectScheme =
    typeof params.redirect === "string" ? params.redirect : "duetoo://auth";

  return (
    <AuthPageClient
      initialLang={initialLang}
      hostId={hostId}
      redirectScheme={redirectScheme}
    />
  );
}
