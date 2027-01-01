import AsyncStorage from "@react-native-async-storage/async-storage";

/**
 * AsyncStorage 3.x replaced the v2 batch API (`multiGet`/`multiSet`/
 * `multiRemove`) with `getMany`/`setMany`/`removeMany`. The v2 names are
 * absent from both the v3 types and the v3 runtime, so call sites must use
 * the new API. This helper prefers the v3 batch call and falls back to
 * parallel single-key reads (and a legacy `multiGet` if a host still
 * provides one) so older test doubles and bridges keep working.
 */
type LegacyMultiGetStorage = {
  multiGet?: (keys: string[]) => Promise<[string, string | null][]>;
};

export async function getStorageEntries(keys: string[]): Promise<[string, string | null][]> {
  if (keys.length === 0) return [];
  if (typeof AsyncStorage.getMany === "function") {
    const values = await AsyncStorage.getMany(keys);
    return keys.map((key) => [key, values[key] ?? null] as [string, string | null]);
  }
  const legacy = AsyncStorage as unknown as LegacyMultiGetStorage;
  if (typeof legacy.multiGet === "function") {
    return legacy.multiGet(keys);
  }
  return Promise.all(keys.map(async (key) => [key, await AsyncStorage.getItem(key)] as [string, string | null]));
}
