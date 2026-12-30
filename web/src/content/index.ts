import type { Locale } from "@/lib/utils";
import { arDictionary } from "./ar";
import { enDictionary } from "./en";
import type { SiteDictionary } from "./types";

export function getDictionary(locale: Locale): SiteDictionary {
  return locale === "ar" ? arDictionary : enDictionary;
}

export { arDictionary, enDictionary };
export type * from "./types";
