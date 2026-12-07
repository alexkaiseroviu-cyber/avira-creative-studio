import type { TimelineAsset } from "../timeline/model";

/**
 * Missing-media relink matching (Phase 1 delivered detection; this is
 * the matching half of the flow). A candidate replacement file is
 * matched against a missing asset by, in strict priority order:
 *   1. content hash (exact — same file, wherever it lives now)
 *   2. byte size + duration (very strong for media files)
 *   3. file name (weakest — offered as a suggestion, flagged as such)
 * A hash match always wins over weaker signals, and ambiguous
 * candidates (two files matching equally) are never auto-picked.
 */

export interface RelinkCandidate {
  uri: string;
  fileName?: string;
  sizeBytes?: number;
  durationUs?: number;
  contentHash?: string;
}

export type RelinkMatchStrength = "hash" | "sizeDuration" | "fileName";

export interface RelinkMatch {
  assetId: string;
  candidate: RelinkCandidate;
  strength: RelinkMatchStrength;
  /** True when the match is the only candidate at its strength level
   * and safe to apply without further user confirmation. */
  unambiguous: boolean;
}

function fileNameOf(uri: string): string {
  const tail = uri.split(/[?#]/)[0]?.split("/").pop() ?? "";
  try {
    return decodeURIComponent(tail).toLowerCase();
  } catch {
    return tail.toLowerCase();
  }
}

function assetFileName(asset: TimelineAsset): string {
  return asset.name ? asset.name.toLowerCase() : fileNameOf(asset.uri);
}

function durationClose(a: number, b: number): boolean {
  // Within one frame at 24 fps — encoder metadata rounding differs.
  return Math.abs(a - b) <= 42_000;
}

export function matchRelinkCandidate(asset: TimelineAsset, candidates: RelinkCandidate[]): RelinkMatch | null {
  const byHash = asset.hash
    ? candidates.filter((candidate) => candidate.contentHash && candidate.contentHash === asset.hash)
    : [];
  if (byHash.length > 0) {
    return { assetId: asset.id, candidate: byHash[0]!, strength: "hash", unambiguous: byHash.length === 1 };
  }
  const bySizeDuration = candidates.filter((candidate) =>
    typeof candidate.sizeBytes === "number" && candidate.sizeBytes > 0 && candidate.sizeBytes === asset.sizeBytes &&
    typeof candidate.durationUs === "number" && typeof asset.durationUs === "number" && durationClose(candidate.durationUs, asset.durationUs),
  );
  if (bySizeDuration.length > 0) {
    return { assetId: asset.id, candidate: bySizeDuration[0]!, strength: "sizeDuration", unambiguous: bySizeDuration.length === 1 };
  }
  const name = assetFileName(asset);
  const byName = name
    ? candidates.filter((candidate) => (candidate.fileName ? candidate.fileName.toLowerCase() : fileNameOf(candidate.uri)) === name)
    : [];
  if (byName.length > 0) {
    return { assetId: asset.id, candidate: byName[0]!, strength: "fileName", unambiguous: byName.length === 1 };
  }
  return null;
}

/** Match every missing asset against the candidate set. Candidates are
 * consumed by at most one asset (first match wins, in asset order) so
 * two missing assets never relink to the same file silently. */
export function matchRelinkCandidates(assets: TimelineAsset[], candidates: RelinkCandidate[]): RelinkMatch[] {
  const remaining = [...candidates];
  const matches: RelinkMatch[] = [];
  for (const asset of assets) {
    const match = matchRelinkCandidate(asset, remaining);
    if (match) {
      matches.push(match);
      const index = remaining.indexOf(match.candidate);
      if (index >= 0) remaining.splice(index, 1);
    }
  }
  return matches;
}
