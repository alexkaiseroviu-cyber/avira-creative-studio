export const PRODUCT_NAME = "A.V.I.R.A.";
export const PRODUCT_DESCRIPTOR = "Creative Studio";
export const PRODUCT_EXPANSION = "Adaptive Visual Intelligence for Refined Artistry";
export const PRODUCT_FULL_NAME = `${PRODUCT_NAME} — ${PRODUCT_EXPANSION}`;
export const PARENT_COMPANY_NAME = "VECTRA TECHNOLOGIES";
export const PARENT_COMPANY_LOCKUP = `A ${PARENT_COMPANY_NAME} COMPANY`;
export const PARENT_COMPANY_ROLE = "The home and launcher for the VECTRA application ecosystem";


export type AviraSector = "studio" | "wallpaper" | "photo" | "video";

/** Resolve the active editor sector from the current Expo Router pathname. */
export function resolveAviraSector(pathname: string): AviraSector {
  const route = pathname.split("?")[0]?.replace(/\\/+$/, "") ?? "";
  if (route.endsWith("/editor/wallpaper")) return "wallpaper";
  if (route.endsWith("/editor/photo")) return "photo";
  if (route.endsWith("/editor/video")) return "video";
  return "studio";
}
