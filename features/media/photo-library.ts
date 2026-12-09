
import { Platform } from "react-native";
import { getAviraMediaCore } from "../../modules/avira-media-core/native-bridge";

/**
 * Save a rendered image file into the system photo library, via the
 * AVIRAMediaCore native module (PHPhotoLibrary on iOS, MediaStore on
 * Android). This is the honest route for photo/wallpaper outputs: iOS has
 * no public API to set a wallpaper directly, so "apply" for wallpaper in
 * AVIRA means a correctly-sized image in the user's photo library, with
 * in-app wording that says exactly that.
 *
 * The wrapper never pretends success: it reports saved / denied /
 * unavailable distinctly so the UI can tell the user the truth.
 */

export type PhotoLibrarySaveResult =
  | { status: "saved" }
  | { status: "denied"; reason: string }
  | { status: "unavailable"; reason: string };

type NativePhotoLibraryModule = {
  saveToPhotoLibrary?: (request: { uri: string }) => Promise<{ saved: boolean }>;
};

function nativeModule(): NativePhotoLibraryModule | null {
  if (Platform.OS === "web") return null;
  try {
    return getAviraMediaCore<NativePhotoLibraryModule>();
  } catch {
    return null;
  }
}

export async function saveImageToPhotoLibrary(uri: string): Promise<PhotoLibrarySaveResult> {
  const module = nativeModule();
  if (!module?.saveToPhotoLibrary) {
    return { status: "unavailable", reason: "Photo-library saving requires a development build that includes AVIRAMediaCore." };
  }
  try {
    const result = await module.saveToPhotoLibrary({ uri });
    return result?.saved ? { status: "saved" } : { status: "denied", reason: "The system did not save the image to the photo library." };
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    if (/permission|denied|authoriz/i.test(message)) return { status: "denied", reason: message };
    return { status: "unavailable", reason: message };
  }
}
