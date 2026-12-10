import type { ComponentType } from "react";
import {
  Platform,
  requireNativeComponent,
  type ViewProps,
} from "react-native";

import type { CompositionPlaybackStatus } from "../features/media/composition-player";

/**
 * Native player view managed by AVIRACompositionPlayerViewManager.
 * iOS supports compiled multitrack compositions. Android currently registers
 * a single-item ExoPlayer view and remains below composition-player parity.
 * Web continues to use fallback preview paths.
 */
export interface CompositionPlayerViewProps extends ViewProps {
  playerId: string;
  playing?: boolean;
  onPlaybackStatus?: (event: { nativeEvent: CompositionPlaybackStatus }) => void;
}

type NativeCompositionPlayerViewComponent =
  ComponentType<CompositionPlayerViewProps>;

function resolveNativeView(): NativeCompositionPlayerViewComponent | null {
  if (Platform.OS !== "ios" && Platform.OS !== "android") return null;
  try {
    return requireNativeComponent<CompositionPlayerViewProps>(
      "AVIRACompositionPlayerView",
    ) as NativeCompositionPlayerViewComponent;
  } catch {
    return null;
  }
}

export const CompositionPlayerView = resolveNativeView();
export const compositionPlayerViewAvailable = CompositionPlayerView !== null;
