// `pnpm expo-go` sets AVIRA_EXPO_GO. Without it, the bare React Native config is used.
module.exports = process.env.AVIRA_EXPO_GO === "1" ? require("./expo-go/metro-config") : bareConfig();

function bareConfig() {
  const { getDefaultConfig, mergeConfig } = require("@react-native/metro-config");
  const { withNativeWind } = require("nativewind/metro");

  const config = {};
  const nativeWindConfig = withNativeWind(mergeConfig(getDefaultConfig(__dirname), config), {
    input: "./global.css",
  });

  const previousRewriteRequestUrl = nativeWindConfig.server?.rewriteRequestUrl;
  nativeWindConfig.server = {
    ...nativeWindConfig.server,
    rewriteRequestUrl: (requestUrl) => {
      const rewrittenUrl = previousRewriteRequestUrl ? previousRewriteRequestUrl(requestUrl) : requestUrl;
      const absolute = rewrittenUrl.startsWith("http://") || rewrittenUrl.startsWith("https://");
      const parsed = new URL(rewrittenUrl, "http://metro.local");
      if (!parsed.pathname.endsWith(".bundle")) return rewrittenUrl;
      parsed.searchParams.set("sourceMap", "true");
      parsed.searchParams.set("inlineSourceMap", "true");
      return absolute ? parsed.toString() : `${parsed.pathname}${parsed.search}${parsed.hash}`;
    },
  };

  return nativeWindConfig;
}
