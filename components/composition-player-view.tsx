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
 * Android and web deliberately expose no view until their native renderers
 * are implemented; callers must use their existing fallback preview paths.
 */
export interface CompositionPlayerViewProps extends ViewProps {
  playerId: string;
  playing?: boolean;
  onPlaybackStatus?: (event: { nativeEvent: CompositionPlaybackStatus }) => void;
}

type NativeCompositionPlayerViewComponent =
  ComponentType<CompositionPlayerViewProps>;

function resolveNativeView(): NativeCompositionPlayerViewComponent | null {
  if (Platform.OS !== "ios") return null;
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
