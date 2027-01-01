const path = require("node:path");

module.exports = function (api) {
  const expoGo = process.env.AVIRA_EXPO_GO === "1";
  api.cache.using(() => expoGo);
  if (expoGo) {
    // Resolved through `expo`, which depends on it, so hoisting does not matter.
    // This preset adds the Worklets plugin itself.
    const preset = require.resolve("babel-preset-expo", {
      paths: [path.dirname(require.resolve("expo/package.json"))],
    });
    return { presets: [[preset, { jsxImportSource: "nativewind" }], "nativewind/babel"] };
  }
  return {
    presets: ["module:@react-native/babel-preset", "nativewind/babel"],
    plugins: ["react-native-worklets/plugin"],
  };
};
