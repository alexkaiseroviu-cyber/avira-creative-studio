const { getDefaultConfig, mergeConfig } = require("@react-native/metro-config");
const { withNativeWind } = require("nativewind/metro");
const path = require("path");

// The codebase imports via the "@/..." alias (see tsconfig paths). Metro
// does not read tsconfig paths by itself, so map the alias explicitly —
// without this, bare-Metro bundling (react-native bundle / CI) cannot
// resolve any aliased import.
const ALIASES = {
  "@": path.resolve(__dirname),
  "@shared": path.resolve(__dirname, "shared"),
};

const config = {
  resolver: {
    resolveRequest: (context, moduleName, platform) => {
      for (const [alias, target] of Object.entries(ALIASES)) {
        if (moduleName === alias || moduleName.startsWith(alias + "/")) {
          return context.resolveRequest(
            { ...context, originModulePath: path.join(target, "__metro_alias_origin__.js") },
            target + moduleName.slice(alias.length),
            platform,
          );
        }
      }
      return context.resolveRequest(context, moduleName, platform);
    },
  },
};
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

module.exports = nativeWindConfig;
