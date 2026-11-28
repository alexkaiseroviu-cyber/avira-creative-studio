import { useAudioPlayer } from "expo-audio";
import * as Haptics from "expo-haptics";
import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { Platform } from "react-native";

const tapSound = require("../assets/audio/avira-tap.wav");
type FeedbackKind = "tap" | "select" | "commit" | "success";
type FeedbackContextValue = { trigger: (kind?: FeedbackKind) => void };
const FeedbackContext = createContext<FeedbackContextValue>({ trigger: () => undefined });

export function AviraFeedbackProvider({ children }: { children: React.ReactNode }) {
  const [playSound, setPlaySound] = useState<(() => void) | null>(null);
  const trigger = useCallback((kind: FeedbackKind = "tap") => {
    const haptic = kind === "success" ? Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success) : kind === "commit" ? Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium) : kind === "select" ? Haptics.selectionAsync() : Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light);
    if (Platform.OS !== "web") void haptic.catch(() => undefined);
    playSound?.();
  }, [playSound]);
  const value = useMemo(() => ({ trigger }), [trigger]);
  return <FeedbackContext.Provider value={value}>{Platform.OS === "web" ? null : <NativeFeedbackBridge onReady={setPlaySound} />}{children}</FeedbackContext.Provider>;
}

function NativeFeedbackBridge({ onReady }: { onReady: (play: (() => void) | null) => void }) {
  if (Platform.OS === "web") return null;
  return <NativeFeedbackBridgeInner onReady={onReady} />;
}

function NativeFeedbackBridgeInner({ onReady }: { onReady: (play: (() => void) | null) => void }) {
  const player = useAudioPlayer(tapSound, { updateInterval: 0 });
  useEffect(() => {
    onReady(() => {
      try { player.seekTo(0); player.play(); } catch { /* best effort */ }
    });
    return () => onReady(null);
  }, [onReady, player]);
  return null;
}

export function useAviraFeedback() {
  return useContext(FeedbackContext);
}
