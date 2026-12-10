import type { ComponentType } from "react";
import {
  Platform,
  requireNativeComponent,
  type ViewProps,
} from "react-native";

import type { CompositionPlaybackStatus } from "../features/media/composition-player";

/**
 * Native composition player view managed by AVIRACompositionPlayerViewManager.
 * The iOS view is registered by the AVIRAMediaCore React Native package.
 * Android composition player is now registered via AVIRACompositionPlayerViewManager.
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
