const path = require("node:path");
const { getDefaultConfig } = require("expo/metro-config");
const { withNativeWind } = require("nativewind/metro");
const { root, FILE_OVERRIDES, MODULE_OVERRIDES } = require("./overrides");

const files = new Map(
  Object.entries(FILE_OVERRIDES).map(([from, to]) => [path.join(root, from), path.join(root, to)]),
);

const config = getDefaultConfig(root);
const upstream = config.resolver.resolveRequest;

config.resolver.resolveRequest = (context, moduleName, platform) => {
  const resolve = upstream ?? context.resolveRequest;
  if (platform === "web") return resolve(context, moduleName, platform);

  const shim = MODULE_OVERRIDES[moduleName];
  if (shim) return { type: "sourceFile", filePath: path.join(root, shim) };

  const resolved = resolve(context, moduleName, platform);
  const replacement = resolved.type === "sourceFile" ? files.get(resolved.filePath) : undefined;
  return replacement ? { type: "sourceFile", filePath: replacement } : resolved;
};

module.exports = withNativeWind(config, { input: "./global.css" });
