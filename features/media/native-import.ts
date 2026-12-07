import * as DocumentPicker from "expo-document-picker";
import * as ImagePicker from "expo-image-picker";
import type { MediaAsset, NativeMediaImportAdapter } from "@/features/media/assets";
import { getMediaEngine } from "@/features/media/engine";
import { MediaJobQueue } from "@/features/media/job-queue";
import { proxyProfileForKind, validateProxyRequest } from "@/features/media/native-engine";
import { createProxyOutputUri } from "@/features/media/paths";

/**
 * Shared queue for adapter-level proxy jobs. Callers that already own a queue
 * (the assets screen) enqueue through the engine directly; this queue exists
 * so the adapter contract itself is real, not a throwing stub. Resolving or
 * rejecting the returned promise is what lets callers dispatch
 * PROXY_READY / PROXY_FAILED in the media library reducer.
 */
export const proxyJobQueue = new MediaJobQueue();

type PickedMedia = Pick<MediaAsset, "kind" | "name" | "uri" | "mimeType" | "durationMs" | "width" | "height">;

export const expoNativeMediaImportAdapter: NativeMediaImportAdapter = {
  async pickMedia() {
    const permission = await ImagePicker.requestMediaLibraryPermissionsAsync();
    if (!permission.granted && permission.accessPrivileges !== "limited") return [];
    const result = await ImagePicker.launchImageLibraryAsync({ mediaTypes: ["images", "videos"], allowsMultipleSelection: true, quality: 1 });
    if (result.canceled) return [];
    return result.assets.map((asset): PickedMedia => ({
      kind: asset.type === "video" ? "video" : "photo",
      name: asset.fileName ?? (asset.type === "video" ? "Untitled video" : "Untitled photo"),
      uri: asset.uri,
      mimeType: asset.mimeType,
      durationMs: asset.duration ?? undefined,
      width: asset.width || undefined,
      height: asset.height || undefined,
    }));
  },
  async createProxy(asset, onProgress) {
    const engine = getMediaEngine();
    if (!engine.capabilities.proxyGeneration) {
      throw new Error(
        `Native proxy generation is unavailable for this ${asset.kind} in the current build. The original media remains available for editing.`,
      );
    }
    const request = validateProxyRequest({
      assetId: asset.id,
      inputUri: asset.uri,
      outputUri: createProxyOutputUri(asset.id, asset.kind),
      kind: asset.kind,
      width: asset.width,
      height: asset.height,
      ...proxyProfileForKind(asset.kind),
      quality: "preview",
    });
    const job = proxyJobQueue.enqueue("proxy", async (signal, report) => {
      const progress = (value: number) => { report(value); onProgress?.(value); };
      const result = await engine.prepareProxy(request, { signal, onProgress: progress });
      return result.proxyUri;
    });
    return job.promise;
  },
};

/** Phase 1: probe a picked/imported file through the native engine. */
export async function probeMediaAsset(uri: string) {
  return getMediaEngine().probeMedia(uri);
}

export async function captureMedia(): Promise<PickedMedia[]> {
  const permission = await ImagePicker.requestCameraPermissionsAsync();
  if (!permission.granted) return [];
  const result = await ImagePicker.launchCameraAsync({ mediaTypes: ["images", "videos"], quality: 1 });
  if (result.canceled) return [];
  return result.assets.map((asset): PickedMedia => ({
    kind: asset.type === "video" ? "video" : "photo",
    name: asset.fileName ?? (asset.type === "video" ? "Camera video" : "Camera photo"),
    uri: asset.uri,
    mimeType: asset.mimeType,
    durationMs: asset.duration ?? undefined,
    width: asset.width || undefined,
    height: asset.height || undefined,
  }));
}

export async function pickAudioDocuments(): Promise<PickedMedia[]> {
  const result = await DocumentPicker.getDocumentAsync({ type: "audio/*", multiple: true, copyToCacheDirectory: true });
  if (result.canceled) return [];
  return result.assets.map((asset) => ({ kind: "audio" as const, name: asset.name, uri: asset.uri, mimeType: asset.mimeType }));
}
