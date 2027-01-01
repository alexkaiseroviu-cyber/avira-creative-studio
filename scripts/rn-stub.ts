// Minimal react-native stub so pure feature modules can load under tsx/node
// for benchmarking. Only the surface the benchmarked modules touch at
// module scope (Platform) is provided.
export const Platform = { OS: "ios", select: <T,>(options: { ios?: T; default?: T }): T | undefined => options.ios ?? options.default };
export const NativeModules: Record<string, unknown> = {};
export class NativeEventEmitter {
  addListener(): { remove(): void } {
    return { remove: () => undefined };
  }
}
