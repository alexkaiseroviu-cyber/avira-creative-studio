import { NativeEventEmitter, NativeModules, Platform, type NativeModule } from "react-native";
import { requireNativeModule } from "expo-modules-core";

type EventSubscription = { remove: () => void };
type ExpoEventModule = {
  addListener?: (eventName: string, listener: (event: unknown) => void) => EventSubscription;
};

/**
 * Transitional resolver: prefer the bare React Native module when registered,
 * while keeping the existing Expo development build operational during migration.
 * The native implementation and JS API contract remain AVIRAMediaCore.
 */
export function getAviraMediaCore<T>(): T | null {
  if (Platform.OS === "web") return null;
  const reactNativeModule = NativeModules.AVIRAMediaCore as T | undefined;
  if (reactNativeModule) return reactNativeModule;
  try {
    return requireNativeModule<T>("AVIRAMediaCore");
  } catch {
    return null;
  }
}

/** Subscribe through RN's NativeEventEmitter or the legacy Expo event API. */
export function addAviraMediaCoreListener<T>(
  eventName: string,
  listener: (event: T) => void,
): EventSubscription | undefined {
  if (Platform.OS === "web") return undefined;
  const reactNativeModule = NativeModules.AVIRAMediaCore as NativeModule | undefined;
  if (reactNativeModule) {
    return new NativeEventEmitter(reactNativeModule).addListener(eventName, listener);
  }
  try {
    const expoModule = requireNativeModule<ExpoEventModule>("AVIRAMediaCore");
    return expoModule.addListener?.(eventName, listener as (event: unknown) => void);
  } catch {
    return undefined;
  }
}
