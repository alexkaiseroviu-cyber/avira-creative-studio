import Foundation

/// Scaffold for the future Expo/RN native module.
/// The TypeScript fallback remains active until this module is compiled into a
/// development build with AVFoundation/VideoToolbox integration.
final class AVIRAMediaCoreModule {
  func getCapabilities() -> [String: Bool] {
    return [
      "decoding": false,
      "proxyGeneration": false,
      "compositing": false,
      "audioMixing": false,
      "productionExport": false,
    ]
  }

  func renderPreview(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    completion(.failure(NSError(domain: "AVIRAMediaCore", code: 100, userInfo: [NSLocalizedDescriptionKey: "Native preview adapter is not compiled yet."])))
  }

  func prepareProxy(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    completion(.failure(NSError(domain: "AVIRAMediaCore", code: 102, userInfo: [NSLocalizedDescriptionKey: "Native proxy adapter is not compiled yet."])))
  }

  func exportProject(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    completion(.failure(NSError(domain: "AVIRAMediaCore", code: 101, userInfo: [NSLocalizedDescriptionKey: "Native export adapter is not compiled yet."])))
  }
}
