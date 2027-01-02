import { NativeEventEmitter, NativeModules, Platform } from "react-native";

type EventSubscription = { remove: () => void };

type NativeMediaCoreModule = {
  addListener?: (eventName: string) => void;
  removeListeners?: (count: number) => void;
};

/**
 * Bare React Native resolver for AVIRAMediaCore.
 * The native package is registered through React Native autolinking on iOS
 * (A.V.I.R.A. is an iOS-only app). Web intentionally has no native media
 * implementation.
 */
export function getAviraMediaCore<T>(): T | null {
  if (Platform.OS === "web") return null;
  return (NativeModules.AVIRAMediaCore as T | undefined) ?? null;
}

/** Subscribe to native media progress through React Native's event emitter. */
export function addAviraMediaCoreListener<T>(
  eventName: string,
  listener: (event: T) => void,
): EventSubscription | undefined {
  const module = getAviraMediaCore<NativeMediaCoreModule>();
  if (!module) return undefined;
  return new NativeEventEmitter(module as never).addListener(eventName, listener as (...args: readonly object[]) => unknown);
}
