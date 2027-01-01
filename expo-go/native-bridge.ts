/**
 * Expo Go stand-in for the AVIRAMediaCore native module.
 *
 * It implements only what Expo Go can really do: picking, camera capture, local
 * files, probing and haptics. Rendering, export, proxies, composition playback
 * and saving to Photos are left out, so the app's existing "unavailable in this
 * build" paths report them.
 */
import { createAudioPlayer } from "expo-audio";
import * as DocumentPicker from "expo-document-picker";
import { Directory, File, Paths } from "expo-file-system";
import * as Haptics from "expo-haptics";
import * as ImagePicker from "expo-image-picker";

import type { FeedbackKind } from "@/components/avira-feedback";
import type { NativePickedMedia } from "@/features/media/native-picker";

type Metadata = { durationUs: number | null; width: number | null; height: number | null };

/** What the pickers reported, so a later probe of the same file can answer. */
const metadata = new Map<string, Metadata>();

const mediaDirectory = () => new Directory(Paths.document, "avira-media", "imports");

/** Maps the app's virtual `local://` roots into the Expo Go documents directory. */
function fileFor(uri: string): File {
  if (!uri.startsWith("local://")) return new File(uri);
  const segments = uri.slice("local://".length).split("/").filter(Boolean);
  if (segments.includes("..")) throw new Error(`Unsafe media path: ${uri}`);
  return new File(Paths.document, ...segments);
}

async function copyIntoMedia(source: File, name: string): Promise<File> {
  mediaDirectory().create({ intermediates: true, idempotent: true });
  const unique = `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
  const safeName = name.replace(/[^A-Za-z0-9._-]/g, "_").slice(-80) || "media";
  const target = new File(mediaDirectory(), `${unique}-${safeName}`);
  await source.copy(target);
  return target;
}

/** Picker results live in a cache, so keep a copy that survives it. */
async function keep(media: NativePickedMedia): Promise<NativePickedMedia> {
  const stored = await copyIntoMedia(new File(media.uri), media.name);
  metadata.set(stored.uri, {
    durationUs: media.durationMs ? Math.round(media.durationMs * 1000) : null,
    width: media.width ?? null,
    height: media.height ?? null,
  });
  return { ...media, uri: stored.uri };
}

function keepLibraryAsset(asset: ImagePicker.ImagePickerAsset): Promise<NativePickedMedia> {
  const kind = asset.type === "video" ? "video" : "photo";
  return keep({
    kind,
    name: asset.fileName ?? asset.uri.split("/").pop() ?? kind,
    uri: asset.uri,
    mimeType: asset.mimeType,
    durationMs: asset.duration ?? undefined,
    width: asset.width,
    height: asset.height,
    sizeBytes: asset.fileSize,
  });
}

async function pickMedia(kind: NativePickedMedia["kind"] | "all", multiple: boolean): Promise<NativePickedMedia[]> {
  if (kind === "audio") {
    const result = await DocumentPicker.getDocumentAsync({ type: "audio/*", multiple, copyToCacheDirectory: true });
    if (result.canceled) return [];
    return Promise.all(
      result.assets.map((asset) =>
        keep({ kind: "audio", name: asset.name, uri: asset.uri, mimeType: asset.mimeType, sizeBytes: asset.size }),
      ),
    );
  }
  const result = await ImagePicker.launchImageLibraryAsync({
    mediaTypes: kind === "photo" ? "images" : kind === "video" ? "videos" : ["images", "videos"],
    allowsMultipleSelection: multiple,
    quality: 1,
  });
  return result.canceled ? [] : Promise.all(result.assets.map(keepLibraryAsset));
}

async function captureMedia(): Promise<NativePickedMedia[]> {
  const permission = await ImagePicker.requestCameraPermissionsAsync();
  if (!permission.granted) throw new Error("Camera access was not granted.");
  const result = await ImagePicker.launchCameraAsync({ mediaTypes: ["images", "videos"], quality: 1 });
  return result.canceled ? [] : Promise.all(result.assets.map(keepLibraryAsset));
}

/** The document picker reports no duration, so ask the audio player. */
function audioDurationUs(uri: string): Promise<number | null> {
  return new Promise((resolve) => {
    const player = createAudioPlayer(uri);
    let settled = false;
    const finish = (durationUs: number | null) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      subscription.remove();
      player.remove();
      resolve(durationUs);
    };
    const check = () => {
      if (player.isLoaded && player.duration > 0) finish(Math.round(player.duration * 1_000_000));
    };
    const timer = setTimeout(() => finish(null), 5000);
    const subscription = player.addListener("playbackStatusUpdate", check);
    check();
  });
}

export async function probeMedia(uri: string): Promise<Metadata> {
  const known = metadata.get(uri);
  const isAudio = /\.(aac|aiff?|caf|flac|m4a|mp3|wav)$/i.test(uri);
  const durationUs = known?.durationUs ?? (isAudio ? await audioDurationUs(uri) : null);
  return { durationUs, width: known?.width ?? null, height: known?.height ?? null };
}

function playFeedbackHaptic(kind: FeedbackKind): void {
  const notification = {
    success: Haptics.NotificationFeedbackType.Success,
    warning: Haptics.NotificationFeedbackType.Warning,
    error: Haptics.NotificationFeedbackType.Error,
  };
  const feedback =
    kind === "tap" || kind === "select"
      ? Haptics.selectionAsync()
      : kind === "commit"
        ? Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium)
        : Haptics.notificationAsync(notification[kind]);
  feedback.catch((error: unknown) => console.warn("AVIRA haptic feedback failed.", error));
}

const expoGoMediaCore = {
  pickMedia,
  captureMedia,
  playFeedbackHaptic,
  async ensureMediaDirectories() {
    mediaDirectory().create({ intermediates: true, idempotent: true });
    return true;
  },
  async inspectMediaFile({ uri }: { uri: string }) {
    const file = fileFor(uri);
    return { exists: file.exists, sizeBytes: file.exists ? file.size : 0 };
  },
  async deleteMediaFile({ uri }: { uri: string }) {
    const file = fileFor(uri);
    const deleted = file.exists;
    if (deleted) file.delete();
    return { deleted };
  },
  async copyMediaFile({ sourceUri, assetId }: { sourceUri: string; assetId: string }) {
    const source = fileFor(sourceUri);
    const target = await copyIntoMedia(source, `${assetId}-${source.name}`);
    const known = metadata.get(sourceUri);
    if (known) metadata.set(target.uri, known);
    return { uri: target.uri, sizeBytes: target.size, durable: true };
  },
  async writeTextFile({ uri, contents }: { uri: string; contents: string }) {
    const file = fileFor(uri);
    file.parentDirectory.create({ intermediates: true, idempotent: true });
    if (!file.exists) file.create();
    await file.write(contents);
    return { uri: file.uri, sizeBytes: file.size };
  },
};

export function getAviraMediaCore<T>(): T | null {
  return expoGoMediaCore as unknown as T;
}

/** Expo Go emits no native media progress events. */
export function addAviraMediaCoreListener<T>(
  _eventName: string,
  _listener: (event: T) => void,
): { remove: () => void } | undefined {
  return undefined;
}
