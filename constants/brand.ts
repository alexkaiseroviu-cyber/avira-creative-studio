/**
 * AVIRA brand constants — kinetic prism identity + sector marks.
 * Kept in sync with components/avira-brand and assets/branding.
 */

export const AVIRA_BRAND = {
  name: "A.V.I.R.A.",
  product: "Creative Studio",
  wordmark: "AVIRA",
} as const;

export type AviraSector =
  | "photo"
  | "video"
  | "wallpaper"
  | "create"
  | "home"
  | "projects"
  | "assets"
  | "profile";

export const AVIRA_SECTOR_LABEL: Record<AviraSector, string> = {
  photo: "PHOTO",
  video: "VIDEO",
  wallpaper: "WALLPAPER",
  create: "CREATE",
  home: "HOME",
  projects: "PROJECTS",
  assets: "ASSETS",
  profile: "PROFILE",
};
