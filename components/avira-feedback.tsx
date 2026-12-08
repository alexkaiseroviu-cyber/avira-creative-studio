import AsyncStorage from "@react-native-async-storage/async-storage";
import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { Platform } from "react-native";
import { getAviraMediaCore } from "@/modules/avira-media-core/native-bridge";

const PREFERENCES_KEY = "avira.feedback.preferences.v1";
export type FeedbackKind = "tap" | "select" | "commit" | "success" | "warning" | "error";
export type FeedbackPreferences = { hapticsEnabled: boolean; soundsEnabled: boolean; soundVolume: number };
type FeedbackContextValue = {
  preferences: FeedbackPreferences;
  setHapticsEnabled: (enabled: boolean) => void;
  setSoundsEnabled: (enabled: boolean) => void;
  setSoundVolume: (volume: number) => void;
  trigger: (kind?: FeedbackKind) => void;
  previewHaptic: () => void;
  previewSound: () => void;
};
const DEFAULT_PREFERENCES: FeedbackPreferences = { hapticsEnabled: true, soundsEnabled: true, soundVolume: 0.28 };
const FeedbackContext = createContext<FeedbackContextValue>({
  preferences: DEFAULT_PREFERENCES,
  setHapticsEnabled: () => undefined,
  setSoundsEnabled: () => undefined,
  setSoundVolume: () => undefined,
  trigger: () => undefined,
  previewHaptic: () => undefined,
  previewSound: () => undefined,
});

type FeedbackAudioModule = { playFeedbackSound?: (kind: FeedbackKind, volume: number) => void; playFeedbackHaptic?: (kind: FeedbackKind) => void; };

export function AviraFeedbackProvider({ children }: { children: React.ReactNode }) {
  const [preferences, setPreferences] = useState(DEFAULT_PREFERENCES);
  useEffect(() => {
    let active = true;
    AsyncStorage.getItem(PREFERENCES_KEY).then((raw) => {
      if (!active || !raw) return;
      const saved = JSON.parse(raw) as Partial<FeedbackPreferences>;
      setPreferences({
        hapticsEnabled: typeof saved.hapticsEnabled === "boolean" ? saved.hapticsEnabled : DEFAULT_PREFERENCES.hapticsEnabled,
        soundsEnabled: typeof saved.soundsEnabled === "boolean" ? saved.soundsEnabled : DEFAULT_PREFERENCES.soundsEnabled,
        soundVolume: typeof saved.soundVolume === "number" ? Math.max(0, Math.min(1, saved.soundVolume)) : DEFAULT_PREFERENCES.soundVolume,
      });
    }).catch(() => undefined);
    return () => { active = false; };
  }, []);

  const persist = useCallback((next: FeedbackPreferences) => {
    setPreferences(next);
    void AsyncStorage.setItem(PREFERENCES_KEY, JSON.stringify(next)).catch(() => undefined);
  }, []);
  const setHapticsEnabled = useCallback((enabled: boolean) => persist({ ...preferences, hapticsEnabled: enabled }), [persist, preferences]);
  const setSoundsEnabled = useCallback((enabled: boolean) => persist({ ...preferences, soundsEnabled: enabled }), [persist, preferences]);
  const setSoundVolume = useCallback((volume: number) => persist({ ...preferences, soundVolume: Math.max(0, Math.min(1, volume)) }), [persist, preferences]);

  const emitHaptic = useCallback((kind: FeedbackKind) => {
    if (Platform.OS === "web") return;
    getAviraMediaCore<FeedbackAudioModule>()?.playFeedbackHaptic?.(kind);
  }, []);

  const play = useCallback((kind: FeedbackKind = "tap", force = false) => {
    if (Platform.OS === "web" || (!force && !preferences.soundsEnabled)) return;
    const module = getAviraMediaCore<FeedbackAudioModule>();
    module?.playFeedbackSound?.(kind, preferences.soundVolume);
  }, [preferences.soundVolume, preferences.soundsEnabled]);

  const trigger = useCallback((kind: FeedbackKind = "tap") => {
    if (preferences.hapticsEnabled) emitHaptic(kind);
    play(kind);
  }, [emitHaptic, play, preferences.hapticsEnabled]);
  const previewHaptic = useCallback(() => { if (preferences.hapticsEnabled) emitHaptic("commit"); }, [emitHaptic, preferences.hapticsEnabled]);
  const previewSound = useCallback(() => play("tap", true), [play]);

  const value = useMemo(() => ({ preferences, setHapticsEnabled, setSoundsEnabled, setSoundVolume, trigger, previewHaptic, previewSound }), [preferences, setHapticsEnabled, setSoundsEnabled, setSoundVolume, trigger, previewHaptic, previewSound]);
  return <FeedbackContext.Provider value={value}>{children}</FeedbackContext.Provider>;
}

export function useAviraFeedback() { return useContext(FeedbackContext); }
