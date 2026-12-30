import { AccountPageClient } from "@/components/sections/AccountPageClient";

interface AccountPageProps {
  searchParams: Promise<{
    lang?: string;
    welcome?: string;
  }>;
}

export default async function AccountPage({ searchParams }: AccountPageProps) {
  const params = await searchParams;
  const initialLang = params.lang === "ar" ? "ar" : "en";
  const showWelcome = params.welcome === "1";

  return <AccountPageClient initialLang={initialLang} showWelcome={showWelcome} />;
}
