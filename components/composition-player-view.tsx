import { requireNativeView } from "expo";
import type { ViewProps } from "react-native";

import type { CompositionPlaybackStatus } from "../features/media/composition-player";

/**
 * Native composition player view (iOS AVIRACompositionPlayerView). When
 * the native view is not part of this build (Android, Expo Go, web),
 * `CompositionPlayerView` is null and the editor falls back to its
 * existing preview paths with honest labelling — it never renders a
 * dead surface that looks like a player.
 */

export interface CompositionPlayerViewProps extends ViewProps {
  playerId: string;
  playing?: boolean;
  onPlaybackStatus?: (event: { nativeEvent: CompositionPlaybackStatus }) => void;
}

type NativeCompositionPlayerViewComponent =
  React.ComponentType<CompositionPlayerViewProps>;

function loadNativeView(): NativeCompositionPlayerViewComponent | null {
  try {
    return requireNativeView<CompositionPlayerViewProps>(
      "AVIRAMediaCore",
      "AVIRACompositionPlayerView",
    ) as NativeCompositionPlayerViewComponent;
  } catch {
    return null;
  }
}

export const CompositionPlayerView: NativeCompositionPlayerViewComponent | null =
  loadNativeView();

export const compositionPlayerViewAvailable = CompositionPlayerView !== null;
