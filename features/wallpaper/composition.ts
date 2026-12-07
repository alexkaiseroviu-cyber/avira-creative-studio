import type { WallpaperDevice } from "./model";

export type WallpaperLayerId = string;
export type WallpaperBlendMode = "normal" | "multiply" | "screen" | "overlay" | "soft-light" | "hard-light" | "darken" | "lighten" | "difference";
export type WallpaperLayerTransform = {
  /** Canvas-relative position and dimensions, normalized from 0 to 1. */
  x: number;
  y: number;
  width: number;
  height: number;
  rotation: number;
  scaleX: number;
  scaleY: number;
};
export type WallpaperGradientStop = { id: string; color: string; position: number };
export type WallpaperLayerMask = { kind: "alpha" | "luminance"; sourceUri: string; enabled: boolean };
export type WallpaperLayerBase = {
  id: WallpaperLayerId;
  name: string;
  visible: boolean;
  locked: boolean;
  opacity: number;
  blendMode: WallpaperBlendMode;
  transform: WallpaperLayerTransform;
  mask?: WallpaperLayerMask;
};
export type WallpaperImageLayer = WallpaperLayerBase & {
  type: "image";
  sourceUri: string;
  fit: "cover" | "contain" | "fill";
};
export type WallpaperTextLayer = WallpaperLayerBase & {
  type: "text";
  text: string;
  fontFamily: string;
  fontSize: number;
  fontWeight: "regular" | "medium" | "semibold" | "bold";
  color: string;
  alignment: "left" | "center" | "right";
  letterSpacing: number;
  lineHeight: number;
};
export type WallpaperShapeLayer = WallpaperLayerBase & {
  type: "shape";
  shape: "rectangle" | "ellipse" | "line";
  fill: string;
  stroke: string;
  strokeWidth: number;
  cornerRadius: number;
};
export type WallpaperGradientLayer = WallpaperLayerBase & {
  type: "gradient";
  gradientType: "linear" | "radial";
  angle: number;
  stops: WallpaperGradientStop[];
};
export type WallpaperAdjustmentLayer = WallpaperLayerBase & {
  type: "adjustment";
  adjustments: { exposure: number; contrast: number; saturation: number; warmth: number; hue: number };
};
export type WallpaperLayer = WallpaperImageLayer | WallpaperTextLayer | WallpaperShapeLayer | WallpaperGradientLayer | WallpaperAdjustmentLayer;

export type WallpaperCompositionDocument = {
  schemaVersion: 1;
  id: string;
  title: string;
  device: WallpaperDevice;
  canvas: { width: number; height: number; background: string };
  layers: WallpaperLayer[];
  selectedLayerId: WallpaperLayerId | null;
  guides: { safeZones: boolean; grid: boolean; centerLines: boolean };
  revision: number;
  updatedAt: string;
};

export type WallpaperLayerPatch =
  | Partial<Omit<WallpaperImageLayer, "id" | "type">>
  | Partial<Omit<WallpaperTextLayer, "id" | "type">>
  | Partial<Omit<WallpaperShapeLayer, "id" | "type">>
  | Partial<Omit<WallpaperGradientLayer, "id" | "type">>
  | Partial<Omit<WallpaperAdjustmentLayer, "id" | "type">>;

export type WallpaperCompositionAction =
  | { type: "LAYER_ADD"; layer: WallpaperLayer }
  | { type: "LAYER_UPDATE"; id: WallpaperLayerId; patch: WallpaperLayerPatch }
  | { type: "LAYER_REMOVE"; id: WallpaperLayerId }
  | { type: "LAYER_DUPLICATE"; id: WallpaperLayerId; duplicateId: WallpaperLayerId }
  | { type: "LAYER_REORDER"; id: WallpaperLayerId; toIndex: number }
  | { type: "LAYER_SELECT"; id: WallpaperLayerId | null }
  | { type: "DEVICE_SET"; device: WallpaperDevice; width: number; height: number }
  | { type: "CANVAS_BACKGROUND_SET"; color: string }
  | { type: "GUIDE_TOGGLE"; guide: keyof WallpaperCompositionDocument["guides"] }
  | { type: "DOCUMENT_RENAME"; title: string };

export type WallpaperEditorHistory = {
  past: WallpaperCompositionDocument[];
  present: WallpaperCompositionDocument;
  future: WallpaperCompositionDocument[];
};

const MAX_LAYERS = 100;
const MAX_HISTORY = 50;
const clamp = (value: number, min: number, max: number) => Math.max(min, Math.min(max, value));

export function createWallpaperComposition(id: string, title = "Untitled wallpaper"): WallpaperCompositionDocument {
  return {
    schemaVersion: 1,
    id,
    title,
    device: "iphone",
    canvas: { width: 1320, height: 2868, background: "#09090B" },
    layers: [],
    selectedLayerId: null,
    guides: { safeZones: true, grid: false, centerLines: false },
    revision: 0,
    updatedAt: new Date().toISOString(),
  };
}

export function createWallpaperEditorHistory(document: WallpaperCompositionDocument): WallpaperEditorHistory {
  return { past: [], present: document, future: [] };
}

function commit(history: WallpaperEditorHistory, next: WallpaperCompositionDocument): WallpaperEditorHistory {
  if (next === history.present) return history;
  return {
    past: [...history.past, history.present].slice(-MAX_HISTORY),
    present: { ...next, revision: history.present.revision + 1, updatedAt: new Date().toISOString() },
    future: [],
  };
}

export function wallpaperCompositionReducer(history: WallpaperEditorHistory, action: WallpaperCompositionAction): WallpaperEditorHistory {
  const document = history.present;
  let next: WallpaperCompositionDocument = document;
  switch (action.type) {
    case "LAYER_ADD": {
      if (document.layers.length >= MAX_LAYERS || document.layers.some((layer) => layer.id === action.layer.id)) return history;
      next = { ...document, layers: [...document.layers, action.layer], selectedLayerId: action.layer.id };
      break;
    }
    case "LAYER_UPDATE": {
      const index = document.layers.findIndex((layer) => layer.id === action.id);
      if (index < 0 || (document.layers[index].locked && action.patch.locked !== false)) return history;
      const current = document.layers[index];
      const patch = action.patch as Partial<WallpaperLayer>;
      const updated = { ...current, ...patch, id: current.id, type: current.type } as WallpaperLayer;
      if (updated.type === "text" && current.type === "text") {
        updated.fontSize = clamp(updated.fontSize, 1, 1200);
        updated.letterSpacing = clamp(updated.letterSpacing, -20, 100);
        updated.lineHeight = clamp(updated.lineHeight, 0.5, 4);
      }
      updated.opacity = clamp(updated.opacity, 0, 1);
      updated.transform = {
        ...updated.transform,
        x: clamp(updated.transform.x, -2, 2),
        y: clamp(updated.transform.y, -2, 2),
        width: clamp(updated.transform.width, 0.001, 4),
        height: clamp(updated.transform.height, 0.001, 4),
        rotation: ((updated.transform.rotation % 360) + 360) % 360,
        scaleX: clamp(updated.transform.scaleX, -4, 4),
        scaleY: clamp(updated.transform.scaleY, -4, 4),
      };
      next = { ...document, layers: document.layers.map((layer, i) => i === index ? updated : layer) };
      break;
    }
    case "LAYER_REMOVE": {
      if (!document.layers.some((layer) => layer.id === action.id)) return history;
      const layers = document.layers.filter((layer) => layer.id !== action.id);
      next = { ...document, layers, selectedLayerId: document.selectedLayerId === action.id ? (layers.at(-1)?.id ?? null) : document.selectedLayerId };
      break;
    }
    case "LAYER_DUPLICATE": {
      const source = document.layers.find((layer) => layer.id === action.id);
      if (!source || document.layers.length >= MAX_LAYERS || document.layers.some((layer) => layer.id === action.duplicateId)) return history;
      const duplicate = { ...source, id: action.duplicateId, name: `${source.name} copy`, locked: false, transform: { ...source.transform, x: source.transform.x + 0.02, y: source.transform.y + 0.02 } } as WallpaperLayer;
      const index = document.layers.findIndex((layer) => layer.id === action.id);
      const layers = [...document.layers];
      layers.splice(index + 1, 0, duplicate);
      next = { ...document, layers, selectedLayerId: duplicate.id };
      break;
    }
    case "LAYER_REORDER": {
      const from = document.layers.findIndex((layer) => layer.id === action.id);
      if (from < 0) return history;
      const to = clamp(Math.trunc(action.toIndex), 0, document.layers.length - 1);
      if (from === to) return history;
      const layers = [...document.layers];
      const [layer] = layers.splice(from, 1);
      layers.splice(to, 0, layer);
      next = { ...document, layers };
      break;
    }
    case "LAYER_SELECT":
      if (action.id !== null && !document.layers.some((layer) => layer.id === action.id)) return history;
      next = document.selectedLayerId === action.id ? document : { ...document, selectedLayerId: action.id };
      break;
    case "DEVICE_SET":
      next = { ...document, device: action.device, canvas: { ...document.canvas, width: Math.max(1, Math.round(action.width)), height: Math.max(1, Math.round(action.height)) } };
      break;
    case "CANVAS_BACKGROUND_SET":
      next = { ...document, canvas: { ...document.canvas, background: action.color } };
      break;
    case "GUIDE_TOGGLE":
      next = { ...document, guides: { ...document.guides, [action.guide]: !document.guides[action.guide] } };
      break;
    case "DOCUMENT_RENAME":
      next = { ...document, title: action.title.trim().slice(0, 120) || "Untitled wallpaper" };
      break;
  }
  return commit(history, next);
}

export function undoWallpaperComposition(history: WallpaperEditorHistory): WallpaperEditorHistory {
  if (history.past.length === 0) return history;
  const previous = history.past[history.past.length - 1];
  return { past: history.past.slice(0, -1), present: previous, future: [history.present, ...history.future].slice(0, MAX_HISTORY) };
}

export function redoWallpaperComposition(history: WallpaperEditorHistory): WallpaperEditorHistory {
  if (history.future.length === 0) return history;
  const [next, ...future] = history.future;
  return { past: [...history.past, history.present].slice(-MAX_HISTORY), present: next, future };
}
