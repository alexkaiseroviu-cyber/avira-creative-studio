/**
 * Expo Go stand-in for @react-native-async-storage/async-storage.
 *
 * The repo installs 3.x, whose native module is not the one Expo Go ships, so this
 * keeps one file per key with expo-file-system. It covers the methods AVIRA calls.
 */
import { Directory, File, Paths } from "expo-file-system";

const directory = () => new Directory(Paths.document, "avira-expo-go-storage");

// Reversible, and leaves nothing in the file name that a URI would percent-encode.
const encodeKey = (key: string) =>
  key.replace(/[^A-Za-z0-9._-]/g, (char) => `~${char.charCodeAt(0).toString(16).padStart(4, "0")}`);
const decodeKey = (name: string) =>
  name.replace(/~([0-9a-f]{4})/g, (_match, hex: string) => String.fromCharCode(parseInt(hex, 16)));

const fileFor = (key: string) => new File(directory(), encodeKey(key));

async function getItem(key: string): Promise<string | null> {
  const file = fileFor(key);
  return file.exists ? file.text() : null;
}

async function setItem(key: string, value: string): Promise<void> {
  directory().create({ intermediates: true, idempotent: true });
  const file = fileFor(key);
  if (!file.exists) file.create();
  await file.write(value);
}

async function removeItem(key: string): Promise<void> {
  const file = fileFor(key);
  if (file.exists) file.delete();
}

async function getAllKeys(): Promise<string[]> {
  const root = directory();
  if (!root.exists) return [];
  return root.list().flatMap((entry) => (entry instanceof File ? [decodeKey(entry.name)] : []));
}

async function multiGet(keys: readonly string[]): Promise<[string, string | null][]> {
  return Promise.all(keys.map(async (key): Promise<[string, string | null]> => [key, await getItem(key)]));
}

export default { getItem, setItem, removeItem, getAllKeys, multiGet };
