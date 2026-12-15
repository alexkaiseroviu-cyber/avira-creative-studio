import { Platform } from "react-native";
import { getAviraMediaCore } from "@/modules/avira-media-core/native-bridge";

export type NativePickedMedia = {
  kind: "photo" | "video" | "audio";
  name: string;
  uri: string;
  mimeType?: string;
  durationMs?: number;
  width?: number;
  height?: number;
  sizeBytes?: number;
};

type NativePickerModule = {
  pickMedia?: (kind: "photo" | "video" | "audio" | "all", multiple: boolean) => Promise<NativePickedMedia[]>;
  captureMedia?: () => Promise<NativePickedMedia[]>;
};

/** Opens the platform-native media/document picker and returns durable app-owned file URIs. */
export async function pickNativeMedia(
  kind: "photo" | "video" | "audio" | "all",
  multiple = false,
): Promise<NativePickedMedia[]> {
  if (Platform.OS === "web") {
    throw new Error("Media selection is available in the native iOS and Android apps.");
  }
  const module = getAviraMediaCore<NativePickerModule>();
  if (!module?.pickMedia) {
    throw new Error("Native media selection is unavailable in this build. Rebuild the app with AVIRAMediaCore.");
  }
  return module.pickMedia(kind, multiple);
}

/** Opens the native camera flow and imports captured photos/videos into durable storage. */
export async function captureNativeMedia(): Promise<NativePickedMedia[]> {
  if (Platform.OS === "web") {
    throw new Error("Camera capture is available in the native iOS and Android apps.");
  }
  const module = getAviraMediaCore<NativePickerModule>();
  if (!module?.captureMedia) {
    throw new Error("Native camera capture is unavailable in this build. Rebuild the app with AVIRAMediaCore.");
  }
  return module.captureMedia();
}
