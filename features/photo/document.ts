/**
 * Photo document factory, defaults, serialisation, and reducer.
 * Non-destructive. History is grouped (no per-slider-tick entries).
 */

import {
  type PhotoAction,
  type PhotoAdjustments,
  type PhotoCrop,
  type PhotoDocument,
  type HslMixer,
  type ToneCurve,
  type ParametricCurve,
  type HistoryEntry,
  type Snapshot,
} from "./types";
import { defaultHslChannel, identityCurve } from "./math";

export const DEFAULT_ADJUSTMENTS: PhotoAdjustments = {
  exposure: 0, contrast: 0, highlights: 0, shadows: 0, whites: 0, blacks: 0,
  brightness: 0, temperature: 0, tint: 0, vibrance: 0, saturation: 0,
  clarity: 0, texture: 0, dehaze: 0, sharpen: 0, luminanceNoise: 0,
  colorNoise: 0, vignette: 0, grain: 0,
};

export const DEFAULT_HSL: HslMixer = {
  red: defaultHslChannel(), orange: defaultHslChannel(), yellow: defaultHslChannel(),
  green: defaultHslChannel(), aqua: defaultHslChannel(), blue: defaultHslChannel(),
  purple: defaultHslChannel(), magenta: defaultHslChannel(),
};

export const DEFAULT_TONE_CURVE: ToneCurve = {
  rgb: identityCurve(), red: identityCurve(), green: identityCurve(), blue: identityCurve(),
};

export const DEFAULT_PARAMETRIC: ParametricCurve = {
  highlights: 0, lights: 0, darks: 0, shadows: 0,
};

export const DEFAULT_CROP: PhotoCrop = {
  preset: "original", x: 0, y: 0, width: 1, height: 1,
  rotation: 0, straighten: 0, flipHorizontal: false, flipVertical: false, zoom: 1,
};

const MAX_HISTORY = 80;

function uid(prefix: string): string {
  return `${prefix}-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
}

export function createPhotoDocument(title = "Untitled photo"): PhotoDocument {
  const now = Date.now();
  return {
    id: uid("photo"),
    title: title.trim() || "Untitled photo",
    version: 2,
    adjustments: { ...DEFAULT_ADJUSTMENTS },
    hsl: structuredClone(DEFAULT_HSL),
    toneCurve: structuredClone(DEFAULT_TONE_CURVE),
    parametricCurve: { ...DEFAULT_PARAMETRIC },
    crop: { ...DEFAULT_CROP },
    blackAndWhite: false,
    layers: [],
    masks: [],
    localAdjustments: [],
    revision: 0,
    history: [],
    historyIndex: -1,
    snapshots: [],
    createdAt: now,
    updatedAt: now,
  };
}

function pushHistory(doc: PhotoDocument, label: string, action: string): PhotoDocument {
  const entry: HistoryEntry = { id: uid("hist"), label, timestamp: Date.now(), action };
  const history = doc.history.slice(0, doc.historyIndex + 1);
  history.push(entry);
  while (history.length > MAX_HISTORY) history.shift();
  return { ...doc, history, historyIndex: history.length - 1, revision: doc.revision + 1, updatedAt: Date.now() };
}

function clampAdj(v: number): number {
  return Math.max(-100, Math.min(100, Math.round(v)));
}

export function photoReducer(document: PhotoDocument, action: PhotoAction): PhotoDocument {
  switch (action.type) {
    case "SOURCE_SELECTED":
      return { ...document, sourceUri: action.uri, sourceWidth: action.width, sourceHeight: action.height, sourceColorSpace: action.colorSpace ?? "unknown", revision: document.revision + 1, updatedAt: Date.now() };
    case "ADJUSTMENT_SET":
      return { ...document, adjustments: { ...document.adjustments, [action.key]: clampAdj(action.value) }, activePreset: undefined, revision: document.revision + 1, updatedAt: Date.now() };
    case "ADJUSTMENTS_BATCH": {
      const next = { ...document.adjustments };
      for (const [k, v] of Object.entries(action.values)) {
        if (v !== undefined) next[k as keyof PhotoAdjustments] = clampAdj(v);
      }
      return { ...document, adjustments: next, activePreset: undefined, revision: document.revision + 1, updatedAt: Date.now() };
    }
    case "HSL_SET": {
      const channel = { ...document.hsl[action.channel] };
      channel[action.component] = clampAdj(action.value);
      return { ...document, hsl: { ...document.hsl, [action.channel]: channel }, revision: document.revision + 1, updatedAt: Date.now() };
    }
    case "CURVE_SET":
      return { ...document, toneCurve: { ...document.toneCurve, [action.channel]: action.points }, revision: document.revision + 1, updatedAt: Date.now() };
    case "PARAMETRIC_SET":
      return { ...document, parametricCurve: { ...document.parametricCurve, [action.key]: clampAdj(action.value) }, revision: document.revision + 1, updatedAt: Date.now() };
    case "CROP_SET":
      return { ...document, crop: { ...document.crop, ...action.crop }, revision: document.revision + 1, updatedAt: Date.now() };
    case "CROP_PRESET": {
      const crop = { ...document.crop, preset: action.preset };
      if (action.preset === "original" || action.preset === "free") {
        crop.x = 0; crop.y = 0; crop.width = 1; crop.height = 1;
      } else if (action.preset === "square") {
        crop.width = 1; crop.height = 1; crop.x = 0; crop.y = 0;
      }
      return { ...document, crop, revision: document.revision + 1, updatedAt: Date.now() };
    }
    case "ROTATE": {
      const rotation = ((document.crop.rotation + action.degrees) % 360 + 360) % 360;
      return { ...document, crop: { ...document.crop, rotation }, revision: document.revision + 1, updatedAt: Date.now() };
    }
    case "FLIP":
      if (action.axis === "horizontal") {
        return { ...document, crop: { ...document.crop, flipHorizontal: !document.crop.flipHorizontal }, revision: document.revision + 1, updatedAt: Date.now() };
      }
      return { ...document, crop: { ...document.crop, flipVertical: !document.crop.flipVertical }, revision: document.revision + 1, updatedAt: Date.now() };
    case "STRAIGHTEN":
      return { ...document, crop: { ...document.crop, straighten: Math.max(-45, Math.min(45, action.degrees)) }, revision: document.revision + 1, updatedAt: Date.now() };
    case "BLACK_AND_WHITE":
      return { ...document, blackAndWhite: action.enabled, revision: document.revision + 1, updatedAt: Date.now() };
    case "MONO_MIXER":
      return { ...document, monoMixer: { red: clampAdj(action.red), green: clampAdj(action.green), blue: clampAdj(action.blue) }, revision: document.revision + 1, updatedAt: Date.now() };
    case "LAYER_ADD":
      return { ...document, layers: [...document.layers, action.layer], revision: document.revision + 1, updatedAt: Date.now() };
    case "LAYER_UPDATE":
      return { ...document, layers: document.layers.map((l) => (l.id === action.id ? { ...l, ...action.patch } : l)), revision: document.revision + 1, updatedAt: Date.now() };
    case "LAYER_REMOVE":
      return { ...document, layers: document.layers.filter((l) => l.id !== action.id), revision: document.revision + 1, updatedAt: Date.now() };
    case "LAYER_REORDER": {
      const map = new Map(document.layers.map((l) => [l.id, l]));
      const ordered = action.orderedIds.map((id) => map.get(id)).filter(Boolean) as typeof document.layers;
      return { ...document, layers: ordered, revision: document.revision + 1, updatedAt: Date.now() };
    }
    case "MASK_ADD":
      return { ...document, masks: [...document.masks, action.mask], revision: document.revision + 1, updatedAt: Date.now() };
    case "MASK_UPDATE":
      return { ...document, masks: document.masks.map((m) => (m.id === action.id ? { ...m, ...action.patch } : m)), revision: document.revision + 1, updatedAt: Date.now() };
    case "MASK_REMOVE":
      return { ...document, masks: document.masks.filter((m) => m.id !== action.id), localAdjustments: document.localAdjustments.filter((la) => la.maskId !== action.id), revision: document.revision + 1, updatedAt: Date.now() };
    case "LOCAL_ADD":
      return { ...document, localAdjustments: [...document.localAdjustments, action.local], revision: document.revision + 1, updatedAt: Date.now() };
    case "LOCAL_UPDATE":
      return { ...document, localAdjustments: document.localAdjustments.map((la) => (la.id === action.id ? { ...la, ...action.patch } : la)), revision: document.revision + 1, updatedAt: Date.now() };
    case "LOCAL_REMOVE":
      return { ...document, localAdjustments: document.localAdjustments.filter((la) => la.id !== action.id), revision: document.revision + 1, updatedAt: Date.now() };
    case "PRESET_APPLY": {
      const next = { ...document.adjustments };
      for (const [k, v] of Object.entries(action.adjustments)) {
        if (v !== undefined) next[k as keyof PhotoAdjustments] = clampAdj(v);
      }
      return pushHistory({ ...document, adjustments: next, activePreset: action.name }, `Preset: ${action.name}`, "PRESET_APPLY");
    }
    case "GROUPED_COMMIT":
      return pushHistory(document, action.label, "GROUPED_COMMIT");
    case "HISTORY_UNDO":
      if (document.historyIndex < 0) return document;
      return { ...document, historyIndex: document.historyIndex - 1, revision: document.revision + 1, updatedAt: Date.now() };
    case "HISTORY_REDO":
      if (document.historyIndex >= document.history.length - 1) return document;
      return { ...document, historyIndex: document.historyIndex + 1, revision: document.revision + 1, updatedAt: Date.now() };
    case "SNAPSHOT_CREATE": {
      const snap: Snapshot = {
        id: uid("snap"),
        name: action.name,
        createdAt: Date.now(),
        document: {
          id: document.id, title: document.title, version: document.version,
          sourceUri: document.sourceUri, sourceWidth: document.sourceWidth, sourceHeight: document.sourceHeight,
          sourceColorSpace: document.sourceColorSpace,
          adjustments: structuredClone(document.adjustments),
          hsl: structuredClone(document.hsl),
          toneCurve: structuredClone(document.toneCurve),
          parametricCurve: structuredClone(document.parametricCurve),
          crop: structuredClone(document.crop),
          blackAndWhite: document.blackAndWhite,
          monoMixer: document.monoMixer ? { ...document.monoMixer } : undefined,
          layers: structuredClone(document.layers),
          masks: structuredClone(document.masks),
          localAdjustments: structuredClone(document.localAdjustments),
          activePreset: document.activePreset,
          revision: document.revision,
          createdAt: document.createdAt,
          updatedAt: document.updatedAt,
        },
      };
      return { ...document, snapshots: [...document.snapshots, snap], revision: document.revision + 1, updatedAt: Date.now() };
    }
    case "SNAPSHOT_RESTORE": {
      const snap = document.snapshots.find((s) => s.id === action.id);
      if (!snap) return document;
      const restored = structuredClone(snap.document);
      return {
        ...document,
        ...restored,
        id: document.id,
        history: document.history,
        historyIndex: document.historyIndex,
        snapshots: document.snapshots,
        revision: document.revision + 1,
        updatedAt: Date.now(),
      };
    }
    case "RESET":
      return pushHistory({
        ...document,
        adjustments: { ...DEFAULT_ADJUSTMENTS },
        hsl: structuredClone(DEFAULT_HSL),
        toneCurve: structuredClone(DEFAULT_TONE_CURVE),
        parametricCurve: { ...DEFAULT_PARAMETRIC },
        crop: { ...DEFAULT_CROP },
        blackAndWhite: false,
        monoMixer: undefined,
        layers: [],
        masks: [],
        localAdjustments: [],
        activePreset: undefined,
      }, "Reset", "RESET");
    case "TITLE_SET":
      return { ...document, title: action.title.trim() || document.title, updatedAt: Date.now() };
    default:
      return document;
  }
}

export function serializeDocument(doc: PhotoDocument): string {
  return JSON.stringify(doc);
}

export function deserializeDocument(json: string): PhotoDocument {
  const raw = JSON.parse(json) as PhotoDocument;
  if (raw.version !== 2) {
    throw new Error(`Unsupported photo document version: ${(raw as { version?: number }).version}`);
  }
  return raw;
}

export function documentContentHash(doc: PhotoDocument): string {
  const { history, historyIndex, snapshots, lastAutosaveAt, updatedAt, revision, ...core } = doc;
  return `${revision}:${JSON.stringify(core)}`;
}
