import AsyncStorage from "@react-native-async-storage/async-storage";
import { useAudioPlayer } from "expo-audio";
import * as Haptics from "expo-haptics";
import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { Platform } from "react-native";

const tapSound = require("../assets/audio/avira-tap.wav");
const PREFERENCES_KEY = "avira.feedback.preferences.v1";

export type FeedbackKind = "tap" | "select" | "commit" | "success" | "warning" | "error";
export type FeedbackPreferences = {
  hapticsEnabled: boolean;
  soundsEnabled: boolean;
  soundVolume: number;
};

type FeedbackContextValue = {
  preferences: FeedbackPreferences;
  setHapticsEnabled: (enabled: boolean) => void;
  setSoundsEnabled: (enabled: boolean) => void;
  setSoundVolume: (volume: number) => void;
  trigger: (kind?: FeedbackKind) => void;
  previewHaptic: () => void;
  previewSound: () => void;
};

const DEFAULT_PREFERENCES: FeedbackPreferences = {
  hapticsEnabled: true,
  soundsEnabled: true,
  soundVolume: 0.28,
};

const FeedbackContext = createContext<FeedbackContextValue>({
  preferences: DEFAULT_PREFERENCES,
  setHapticsEnabled: () => undefined,
  setSoundsEnabled: () => undefined,
  setSoundVolume: () => undefined,
  trigger: () => undefined,
  previewHaptic: () => undefined,
  previewSound: () => undefined,
});

export function AviraFeedbackProvider({ children }: { children: React.ReactNode }) {
  const [preferences, setPreferences] = useState(DEFAULT_PREFERENCES);
  const [playSound, setPlaySound] = useState<(() => void) | null>(null);

  useEffect(() => {
    let active = true;
    AsyncStorage.getItem(PREFERENCES_KEY)
      .then((raw) => {
        if (!active || !raw) return;
        const saved = JSON.parse(raw) as Partial<FeedbackPreferences>;
        setPreferences({
          hapticsEnabled: typeof saved.hapticsEnabled === "boolean" ? saved.hapticsEnabled : DEFAULT_PREFERENCES.hapticsEnabled,
          soundsEnabled: typeof saved.soundsEnabled === "boolean" ? saved.soundsEnabled : DEFAULT_PREFERENCES.soundsEnabled,
          soundVolume: typeof saved.soundVolume === "number" ? Math.max(0, Math.min(1, saved.soundVolume)) : DEFAULT_PREFERENCES.soundVolume,
        });
      })
      .catch(() => undefined);
    return () => { active = false; };
  }, []);

  const persist = useCallback((next: FeedbackPreferences) => {
    setPreferences(next);
    void AsyncStorage.setItem(PREFERENCES_KEY, JSON.stringify(next)).catch(() => undefined);
  }, []);

  const setHapticsEnabled = useCallback((enabled: boolean) => {
    persist({ ...preferences, hapticsEnabled: enabled });
  }, [persist, preferences]);

  const setSoundsEnabled = useCallback((enabled: boolean) => {
    persist({ ...preferences, soundsEnabled: enabled });
  }, [persist, preferences]);

  const setSoundVolume = useCallback((volume: number) => {
    persist({ ...preferences, soundVolume: Math.max(0, Math.min(1, volume)) });
  }, [persist, preferences]);

  const emitHaptic = useCallback((kind: FeedbackKind) => {
    if (Platform.OS === "web") return;
    const task = kind === "success"
      ? Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success)
      : kind === "warning"
        ? Haptics.notificationAsync(Haptics.NotificationFeedbackType.Warning)
        : kind === "error"
          ? Haptics.notificationAsync(Haptics.NotificationFeedbackType.Error)
          : kind === "commit"
            ? Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium)
            : kind === "select"
              ? Haptics.selectionAsync()
              : Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light);
    void task.catch(() => undefined);
  }, []);

  const play = useCallback(() => {
    if (Platform.OS === "web" || !playSound || !preferences.soundsEnabled) return;
    playSound();
  }, [playSound, preferences.soundsEnabled]);

  const trigger = useCallback((kind: FeedbackKind = "tap") => {
    if (preferences.hapticsEnabled) emitHaptic(kind);
    if (kind === "tap" || kind === "select" || kind === "commit") play();
  }, [emitHaptic, play, preferences.hapticsEnabled]);

  const previewHaptic = useCallback(() => emitHaptic("commit"), [emitHaptic]);
  const previewSound = useCallback(() => {
    if (Platform.OS !== "web") playSound?.();
  }, [playSound]);

  const value = useMemo(() => ({
    preferences,
    setHapticsEnabled,
    setSoundsEnabled,
    setSoundVolume,
    trigger,
    previewHaptic,
    previewSound,
  }), [preferences, setHapticsEnabled, setSoundsEnabled, setSoundVolume, trigger, previewHaptic, previewSound]);

  const handleSoundReady = useCallback((playback: () => void) => {
    setPlaySound(() => playback);
  }, []);
  const handleSoundDisposed = useCallback(() => setPlaySound(null), []);

  return (
    <FeedbackContext.Provider value={value}>
      {Platform.OS === "web" ? null : <NativeFeedbackBridge volume={preferences.soundVolume} onReady={handleSoundReady} onDispose={handleSoundDisposed} />}
      {children}
    </FeedbackContext.Provider>
  );
}

function NativeFeedbackBridge({ volume, onReady, onDispose }: {
  volume: number;
  onReady: (playback: () => void) => void;
  onDispose: () => void;
}) {
  const player = useAudioPlayer(tapSound, { updateInterval: 0 });

  useEffect(() => {
    player.volume = volume;
  }, [player, volume]);

  useEffect(() => {
    onReady(() => {
      try {
        player.volume = volume;
        void player.seekTo(0).catch(() => undefined);
        player.play();
      } catch {
        // Audio feedback is best-effort; never interrupt the user's action.
      }
    });
    return onDispose;
  }, [onDispose, onReady, player, volume]);

  return null;
}

export function useAviraFeedback() {
  return useContext(FeedbackContext);
}
