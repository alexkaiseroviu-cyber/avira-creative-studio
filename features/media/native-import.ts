import * as DocumentPicker from "expo-document-picker";
import * as ImagePicker from "expo-image-picker";
import type { MediaAsset, NativeMediaImportAdapter } from "@/features/media/assets";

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
  async createProxy(asset) {
    throw new Error(
      `Native proxy generation is unavailable for this ${asset.kind} in the current build. The original media remains available for editing.`,
    );
  },
};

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
