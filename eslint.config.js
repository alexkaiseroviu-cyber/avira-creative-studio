// https://docs.expo.dev/guides/using-eslint/
import { defineConfig } from "eslint/config";
import expoConfig from "eslint-config-expo/flat.js";

export default defineConfig([
  expoConfig,
  {
    ignores: ["dist/*"],
  },
  {
    // react-native-gesture-handler callbacks are Reanimated worklets: they
    // run on the UI thread and legitimately read/write shared values and
    // call JS callbacks via runOnJS. The React Compiler lint rules
    // (react-hooks/refs, react-hooks/immutability) cannot model worklets,
    // so they are scoped off for the gesture components only. Render-path
    // ref access stays an error everywhere else.
    files: ["components/darkroom/precision-ruler.tsx", "components/darkroom/video-trim-bar.tsx"],
    rules: {
      "react-hooks/refs": "off",
      "react-hooks/immutability": "off",
    },
  },
]);
