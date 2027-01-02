import { vi } from "vitest";

// @react-native-async-storage/async-storage 3.x ships ESM with extensionless
// relative imports ("./createAsyncStorage"), which Node's native ESM loader
// cannot resolve when a test imports the real package. vitest.config.ts
// aliases the bare specifier to the package's own in-memory jest mock, so
// importing the bare specifier here resolves through that alias. Suites
// that declare their own vi.mock factory keep theirs.
vi.mock("@react-native-async-storage/async-storage", async () =>
  await import("@react-native-async-storage/async-storage"),
);
