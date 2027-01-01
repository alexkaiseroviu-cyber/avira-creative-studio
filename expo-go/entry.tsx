/** Expo Go entry. The bare React Native build still starts from ../index.js. */
import { registerRootComponent } from "expo";
import { useFonts } from "expo-font";
import { useEffect } from "react";

import RootLayout from "../app/_layout";

// The files the Xcode project bundles, keyed by the family names the app's styles use.
const FONTS = {
  AVIRADisplayPrototype: require("../ios/AVIRA/Fonts/AVIRADisplayPrototype-Regular.ttf"),
  AVIRAStudioSansPrototype: require("../ios/AVIRA/Fonts/AVIRAStudioSansPrototype-Regular.ttf"),
};

function ExpoGoRoot() {
  const [loaded, error] = useFonts(FONTS);
  useEffect(() => {
    if (error) console.warn("AVIRA fonts failed to load; using system fonts.", error);
  }, [error]);
  return loaded || error ? <RootLayout /> : null;
}

registerRootComponent(ExpoGoRoot);
