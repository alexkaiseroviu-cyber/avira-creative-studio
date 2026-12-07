/**
 * A.V.I.R.A. Photo Editor — Core Types
 * Non-destructive document model for professional editing.
 * Compatible with existing features/photo/model.ts consumers during migration.
 */

export type PhotoAdjustmentKey =
  | "exposure"
  | "contrast"
  | "highlights"
  | "shadows"
  | "whites"
  | "blacks"
  | "brightness"
  | "temperature"
  | "tint"
  | "vibrance"
  | "saturation"
  | "clarity"
  | "texture"
  | "dehaze"
  | "sharpen"
  | "luminanceNoise"
  | "colorNoise"
  | "vignette"
  | "grain";

export type PhotoAdjustments = Record<PhotoAdjustmentKey, number>;

/** HSL per colour channel (hue offset, saturation, luminance) */
export type HslChannel = {
  hue: number; // -180 .. 180
  saturation: number; // -100 .. 100
  luminance: number; // -100 .. 100
};

export type HslMixer = {
  red: HslChannel;
  orange: HslChannel;
  yellow: HslChannel;
  green: HslChannel;
  aqua: HslChannel;
  blue: HslChannel;
  purple: HslChannel;
  magenta: HslChannel;
};

export type CurvePoint = { x: number; y: number }; // 0..1 normalised

export type ToneCurve = {
  rgb: CurvePoint[];
  red: CurvePoint[];
  green: CurvePoint[];
  blue: CurvePoint[];
};

export type ParametricCurve = {
  highlights: number; // -100 .. 100
  lights: number;
  darks: number;
  shadows: number;
};

export type CropPreset =
  | "free"
  | "original"
  | "square"
  | "portrait" // 4:5
  | "landscape" // 16:9
  | "custom";

export type PhotoCrop = {
  preset: CropPreset;
  /** Normalised crop rectangle relative to source (0..1) */
  x: number;
  y: number;
  width: number;
  height: number;
  rotation: number; // degrees, free rotation
  straighten: number; // degrees, usually small
  flipHorizontal: boolean;
  flipVertical: boolean;
  zoom: number;
  /** Perspective corners (normalised). Identity = no correction */
  perspective?: {
    topLeft: { x: number; y: number };
    topRight: { x: number; y: number };
    bottomLeft: { x: number; y: number };
    bottomRight: { x: number; y: number };
  };
};

export type BlendMode =
  | "normal"
  | "multiply"
  | "screen"
  | "overlay"
  | "softLight"
  | "hardLight"
  | "darken"
  | "lighten"
  | "colorDodge"
  | "colorBurn"
  | "difference"
  | "exclusion"
  | "hue"
  | "saturation"
  | "color"
  | "luminosity";

export type MaskType =
  | "brush"
  | "linearGradient"
  | "radialGradient"
  | "luminosity"
  | "colorRange"
  | "subject" // contract only until model present
  | "sky"
  | "background";

export type Mask = {
  id: string;
  type: MaskType;
  inverted: boolean;
  density: number; // 0..1
  feather: number; // px equivalent, relative
  /** Brush strokes or gradient parameters serialised as JSON-safe data */
  data: Record<string, unknown>;
};

export type LocalAdjustment = {
  id: string;
  maskId: string;
  adjustments: Partial<PhotoAdjustments>;
};

export type LayerKind = "image" | "adjustment" | "fill";

export type PhotoLayer = {
  id: string;
  name: string;
  kind: LayerKind;
  visible: boolean;
  opacity: number; // 0..1
  blendMode: BlendMode;
  /** For image layers: source asset id or uri */
  sourceUri?: string;
  /** Adjustment layer payload */
  adjustments?: Partial<PhotoAdjustments>;
  /** Layer mask */
  maskId?: string;
  /** Clipping parent layer id */
  clipTo?: string;
  transform?: {
    x: number;
    y: number;
    scaleX: number;
    scaleY: number;
    rotation: number;
  };
};

export type HistoryEntry = {
  id: string;
  label: string;
  timestamp: number;
  /** Compact diff or full snapshot reference */
  snapshotId?: string;
  action: string;
};

export type Snapshot = {
  id: string;
  name: string;
  createdAt: number;
  document: Omit<PhotoDocument, "history" | "snapshots">;
};

export type PhotoDocument = {
  id: string;
  title: string;
  version: 2;
  sourceUri?: string;
  sourceWidth?: number;
  sourceHeight?: number;
  sourceColorSpace?: "srgb" | "display-p3" | "unknown";
  /** Global adjustments (non-destructive) */
  adjustments: PhotoAdjustments;
  hsl: HslMixer;
  toneCurve: ToneCurve;
  parametricCurve: ParametricCurve;
  crop: PhotoCrop;
  /** Black & white + channel mixer */
  blackAndWhite: boolean;
  monoMixer?: {
    red: number;
    green: number;
    blue: number;
  };
  layers: PhotoLayer[];
  masks: Mask[];
  localAdjustments: LocalAdjustment[];
  activePreset?: string;
  revision: number;
  history: HistoryEntry[];
  historyIndex: number; // current position in history
  snapshots: Snapshot[];
  createdAt: number;
  updatedAt: number;
  /** Autosave / recovery */
  lastAutosaveAt?: number;
};

export type PhotoAction =
  | { type: "SOURCE_SELECTED"; uri: string; width?: number; height?: number; colorSpace?: PhotoDocument["sourceColorSpace"] }
  | { type: "ADJUSTMENT_SET"; key: PhotoAdjustmentKey; value: number }
  | { type: "ADJUSTMENTS_BATCH"; values: Partial<PhotoAdjustments> }
  | { type: "HSL_SET"; channel: keyof HslMixer; component: keyof HslChannel; value: number }
  | { type: "CURVE_SET"; channel: keyof ToneCurve; points: CurvePoint[] }
  | { type: "PARAMETRIC_SET"; key: keyof ParametricCurve; value: number }
  | { type: "CROP_SET"; crop: Partial<PhotoCrop> }
  | { type: "CROP_PRESET"; preset: CropPreset }
  | { type: "ROTATE"; degrees: number }
  | { type: "FLIP"; axis: "horizontal" | "vertical" }
  | { type: "STRAIGHTEN"; degrees: number }
  | { type: "BLACK_AND_WHITE"; enabled: boolean }
  | { type: "MONO_MIXER"; red: number; green: number; blue: number }
  | { type: "LAYER_ADD"; layer: PhotoLayer }
  | { type: "LAYER_UPDATE"; id: string; patch: Partial<PhotoLayer> }
  | { type: "LAYER_REMOVE"; id: string }
  | { type: "LAYER_REORDER"; orderedIds: string[] }
  | { type: "MASK_ADD"; mask: Mask }
  | { type: "MASK_UPDATE"; id: string; patch: Partial<Mask> }
  | { type: "MASK_REMOVE"; id: string }
  | { type: "LOCAL_ADD"; local: LocalAdjustment }
  | { type: "LOCAL_UPDATE"; id: string; patch: Partial<LocalAdjustment> }
  | { type: "LOCAL_REMOVE"; id: string }
  | { type: "PRESET_APPLY"; name: string; adjustments: Partial<PhotoAdjustments> }
  | { type: "HISTORY_UNDO" }
  | { type: "HISTORY_REDO" }
  | { type: "SNAPSHOT_CREATE"; name: string }
  | { type: "SNAPSHOT_RESTORE"; id: string }
  | { type: "RESET" }
  | { type: "TITLE_SET"; title: string }
  | { type: "GROUPED_COMMIT"; label: string }; // end of a slider drag / grouped op

export type RenderQuality = "draft" | "preview" | "final";

export type RenderRequest = {
  document: PhotoDocument;
  quality: RenderQuality;
  /** Target max dimension for preview; ignored for final */
  maxDimension?: number;
  region?: { x: number; y: number; width: number; height: number }; // normalised tile
  signal?: AbortSignal;
  onProgress?: (progress: number) => void;
};

export type RenderResult = {
  uri: string;
  width: number;
  height: number;
  colorSpace: string;
  bytes: number;
  durationMs: number;
};

export type ExportFormat = "jpeg" | "tiff" | "heic" | "png";

export type ExportOptions = {
  format: ExportFormat;
  quality: number; // 0..1 for lossy
  colorSpace: "srgb" | "display-p3";
  bitDepth?: 8 | 16;
  sharpen?: number;
  watermark?: { text?: string; imageUri?: string; opacity: number; position: string };
  maxDimension?: number;
};
