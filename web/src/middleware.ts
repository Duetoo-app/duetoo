import { NextResponse, type NextRequest } from "next/server";

/**
 * Propagates the resolved page locale (`en` | `ar`) in a request header so the
 * root Server Layout renders the exact `<html lang="..." dir="...">` attribute
 * on every localized route (`/en`, `/ar`, `/beta?lang=...`, `/guides?lang=...`,
 * `/privacy?lang=...`, `/terms?lang=...`).
 */
export function middleware(request: NextRequest) {
  const { pathname, searchParams } = request.nextUrl;
  let locale: "en" | "ar" = "en";

  if (pathname === "/ar" || pathname.startsWith("/ar/")) {
    locale = "ar";
  } else if (pathname === "/en" || pathname.startsWith("/en/")) {
    locale = "en";
  } else {
    const langParam = searchParams.get("lang");
    if (langParam === "ar") {
      locale = "ar";
    } else if (langParam === "en") {
      locale = "en";
    } else {
      const accept = (request.headers.get("accept-language") || "").toLowerCase();
      const arIdx = accept.indexOf("ar");
      const enIdx = accept.indexOf("en");
      if (arIdx !== -1 && (enIdx === -1 || arIdx < enIdx)) {
        locale = "ar";
      }
    }
  }

  const requestHeaders = new Headers(request.headers);
  requestHeaders.set("x-duetoo-locale", locale);

  return NextResponse.next({
    request: {
      headers: requestHeaders,
    },
  });
}

export const config = {
  matcher: [
    "/((?!_next/static|_next/image|favicon.ico|icons/|brand/|api/).*)",
  ],
};
