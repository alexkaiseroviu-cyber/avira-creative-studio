import { vi } from "vitest";

// @react-native-async-storage/async-storage 3.x ships ESM with extensionless
// relative imports ("./createAsyncStorage"), which Node's native ESM loader
// cannot resolve when a test imports the real package. Vitest then fails the
// suite on import. Every suite gets the package's own in-memory mock instead,
// unless the test file declares its own vi.mock for the module.
vi.mock("@react-native-async-storage/async-storage", async () =>
  await vi.importActual("@react-native-async-storage/async-storage/jest"),
);
