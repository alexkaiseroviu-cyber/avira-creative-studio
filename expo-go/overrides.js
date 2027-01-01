/* global __dirname */
const path = require("node:path");

const root = path.resolve(__dirname, "..");

/** File the app resolves -> file Expo Go loads instead. */
const FILE_OVERRIDES = {
  "modules/avira-media-core/native-bridge.ts": "expo-go/native-bridge.ts",
  "components/ui/icon-symbol.ios.tsx": "expo-go/icon-symbol.tsx",
  "components/composition-player-view.tsx": "expo-go/composition-player-view.ts",
  "features/media/engine.ts": "expo-go/media-engine.ts",
  "features/projects/native-migration.ios.ts": "features/projects/native-migration.ts",
};

/** Packages whose installed version does not match the native module inside Expo Go. */
const MODULE_OVERRIDES = {
  "@react-native-async-storage/async-storage": "expo-go/async-storage.ts",
};

module.exports = { root, FILE_OVERRIDES, MODULE_OVERRIDES };
