import { readFile, readdir, stat } from "node:fs/promises";
import path from "node:path";

const root = path.resolve("dist");
const vercelConfig = JSON.parse(await readFile("vercel.json", "utf8"));
if (vercelConfig.cleanUrls !== true) {
  throw new Error("Vercel cleanUrls must be enabled so Expo .html route documents resolve at extensionless paths.");
}
const expectedRoutes = [
  "/",
  "/assets",
  "/create",
  "/profile",
  "/projects",
  "/editor/photo",
  "/editor/video",
  "/editor/wallpaper",
  "/vectra",
];

async function collectHtml(directory, relative = "") {
  const entries = await readdir(directory, { withFileTypes: true });
  const files = [];
  for (const entry of entries) {
    const nextRelative = path.join(relative, entry.name);
    if (entry.isDirectory()) {
      files.push(...await collectHtml(path.join(directory, entry.name), nextRelative));
    } else if (entry.isFile() && entry.name.endsWith(".html")) {
      files.push(nextRelative.split(path.sep).join("/"));
    }
  }
  return files;
}

const htmlFiles = await collectHtml(root);
if (!htmlFiles.includes("index.html")) {
  throw new Error("Expo web export did not generate dist/index.html.");
}

const missing = expectedRoutes.filter((route) => {
  if (route === "/") return false;
  const segment = route.slice(1);
  return ![
    `${segment}.html`,
    `${segment}/index.html`,
  ].some((candidate) => htmlFiles.includes(candidate));
});

if (missing.length) {
  console.error("Missing static route documents:", missing.join(", "));
  console.error("Generated HTML documents:", htmlFiles.join(", "));
  process.exit(1);
}

for (const file of htmlFiles) {
  const fullPath = path.join(root, file);
  const details = await stat(fullPath);
  if (details.size < 256) {
    throw new Error(`Static route document is unexpectedly small: ${file}`);
  }
}

console.log(`Web export smoke test passed: ${expectedRoutes.length} routes, ${htmlFiles.length} HTML documents.`);
