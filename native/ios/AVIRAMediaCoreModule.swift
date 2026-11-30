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
    completion(.failure(structuredError(code: "preview_failed", nativeCode: 100, message: "Native preview adapter is not compiled yet.")))
  }

  func prepareProxy(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    completion(.failure(structuredError(code: "proxy_failed", nativeCode: 102, message: "Native proxy adapter is not compiled yet.")))
  }

  func exportProject(_ request: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
    completion(.failure(structuredError(code: "export_failed", nativeCode: 101, message: "Native export adapter is not compiled yet.")))
  }

  private func structuredError(code: String, nativeCode: Int, message: String, recoverable: Bool = true) -> NSError {
    NSError(domain: "AVIRAMediaCore", code: nativeCode, userInfo: [
      NSLocalizedDescriptionKey: message,
      "aviraCode": code,
      "recoverable": recoverable,
      "message": message,
    ])
  }
}
