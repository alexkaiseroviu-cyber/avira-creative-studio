import { fileURLToPath } from "node:url";
import { defineConfig } from "vitest/config";

const projectRoot = fileURLToPath(new URL(".", import.meta.url));

export default defineConfig({
  resolve: {
    alias: {
      "@": projectRoot,
      "@shared": fileURLToPath(new URL("./shared", import.meta.url)),
      // AsyncStorage 3.x ships ESM that imports extensionless files
      // ("./createAsyncStorage") which Node/vitest cannot resolve. Alias
      // the package to its own Jest mock (in-memory, platform-agnostic) so
      // suites that import the real module load; suites that vi.mock the
      // package keep their own doubles.
      "@react-native-async-storage/async-storage": fileURLToPath(
        new URL("./node_modules/@react-native-async-storage/async-storage/lib/module/jest/AsyncStorageMock.js", import.meta.url),
      ),
    },
  },
  test: {
    setupFiles: [fileURLToPath(new URL("./tests/setup/async-storage.ts", import.meta.url))],
  },
});
