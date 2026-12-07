const { getDefaultConfig } = require("expo/metro-config");
const { withNativeWind } = require("nativewind/metro");

const config = getDefaultConfig(__dirname);

const nativeWindConfig = withNativeWind(config, {
  input: "./global.css",
});

// Source Code Explorer needs the source map embedded in the exact bundle it
// inspects. Metro accepts inlineSourceMap as a bundle-request query option;
// it is not a top-level Metro config property.
const expoRewriteRequestUrl = nativeWindConfig.server?.rewriteRequestUrl;

nativeWindConfig.server = {
  ...nativeWindConfig.server,
  rewriteRequestUrl: (requestUrl) => {
    const rewrittenUrl = expoRewriteRequestUrl
      ? expoRewriteRequestUrl(requestUrl)
      : requestUrl;

    const isAbsoluteUrl = rewrittenUrl.startsWith("http://") || rewrittenUrl.startsWith("https://");
    const parsedUrl = new URL(rewrittenUrl, "http://metro.local");

    if (!parsedUrl.pathname.endsWith(".bundle")) {
      return rewrittenUrl;
    }

    // Force Metro to include a base64 inline source map for iOS and Android
    // development bundle requests, even when the requesting debugger omits it.
    parsedUrl.searchParams.set("sourceMap", "true");
    parsedUrl.searchParams.set("inlineSourceMap", "true");

    return isAbsoluteUrl
      ? parsedUrl.toString()
      : `${parsedUrl.pathname}${parsedUrl.search}${parsedUrl.hash}`;
  },
};

module.exports = nativeWindConfig;
