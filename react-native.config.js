// AVIRA is being replatformed as a bare React Native application.
// Expo packages still present for unfinished JS API migrations must not be
// auto-linked into the native projects. Native replacements are registered
// through AVIRAMediaCore and the React Native Community CLI.
const expoPackages = [
  "expo",
  "expo-asset",
  "expo-audio",
  "expo-build-properties",
  "expo-constants",
  "expo-document-picker",
  "expo-file-system",
  "expo-font",
  "expo-haptics",
  "expo-image",
  "expo-image-picker",
  "expo-keep-awake",
  "expo-linking",
  "expo-notifications",
  "expo-router",
  "expo-secure-store",
  "expo-splash-screen",
  "expo-status-bar",
  "expo-symbols",
  "expo-system-ui",
  "expo-updates",
  "expo-video",
  "expo-web-browser",
  "expo-dev-client",
  "@expo/metro-runtime",
  "@expo/vector-icons",
];

module.exports = {
  dependencies: Object.fromEntries(
    expoPackages.map((name) => [name, { platforms: { android: null, ios: null } }]),
  ),
};
