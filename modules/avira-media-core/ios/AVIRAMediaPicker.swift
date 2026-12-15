import Foundation
import React
import PhotosUI
import UniformTypeIdentifiers
import UIKit

/// Native, Expo-free media selection. Files are copied into durable app-owned
/// storage before their URIs are returned to JavaScript.
final class AVIRAMediaPicker: NSObject, PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
  private static var active: AVIRAMediaPicker?
  private var resolve: RCTPromiseResolveBlock?
  private var reject: RCTPromiseRejectBlock?

  static func present(kind: String, multiple: Bool, resolver: @escaping RCTPromiseResolveBlock, rejecter: @escaping RCTPromiseRejectBlock) {
    DispatchQueue.main.async {
      guard active == nil else {
        rejecter("picker_busy", "Another media selection is already open.", nil)
        return
      }
      let picker = AVIRAMediaPicker()
      picker.resolve = resolver
      picker.reject = rejecter
      active = picker
      let controller: UIViewController
      if kind == "audio" {
        let documentPicker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: true)
        documentPicker.allowsMultipleSelection = multiple
        documentPicker.delegate = picker
        controller = documentPicker
      } else {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        if kind == "photo" {
          configuration.filter = .images
        } else if kind == "video" {
          configuration.filter = .videos
        } else {
          configuration.filter = .any(of: [.images, .videos])
        }
        configuration.selectionLimit = multiple ? 0 : 1
        let photoPicker = PHPickerViewController(configuration: configuration)
        photoPicker.delegate = picker
        controller = photoPicker
      }
      guard let root = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .flatMap({ $0.windows })
        .first(where: { $0.isKeyWindow })?.rootViewController else {
        picker.finishFailure(code: "picker_unavailable", message: "iOS could not find an active screen for the media picker.")
        return
      }
      var presenter = root
      while let presented = presenter.presentedViewController { presenter = presented }
      presenter.present(controller, animated: true)
    }
  }

  static func capture(resolver: @escaping RCTPromiseResolveBlock, rejecter: @escaping RCTPromiseRejectBlock) {
    DispatchQueue.main.async {
      guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
        rejecter("camera_unavailable", "This device does not provide a camera.", nil)
        return
      }
      guard active == nil else {
        rejecter("picker_busy", "Another media selection is already open.", nil)
        return
      }
      let coordinator = AVIRAMediaPicker()
      coordinator.resolve = resolver
      coordinator.reject = rejecter
      active = coordinator
      let camera = UIImagePickerController()
      camera.sourceType = .camera
      camera.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
      camera.cameraCaptureMode = .photo
      camera.videoQuality = .typeHigh
      camera.allowsEditing = false
      camera.delegate = coordinator
      guard let root = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .flatMap({ $0.windows })
        .first(where: { $0.isKeyWindow })?.rootViewController else {
        coordinator.finishFailure(code: "camera_unavailable", message: "iOS could not find an active screen for the camera.")
        return
      }
      var presenter = root
      while let presented = presenter.presentedViewController { presenter = presented }
      presenter.present(camera, animated: true)
    }
  }

  func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
    picker.dismiss(animated: true)
    if let movieURL = info[.mediaURL] as? URL {
      finish([copyIntoDurableStorage(movieURL, kind: "video", suggestedName: movieURL.lastPathComponent)].compactMap { $0 })
      return
    }
    if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.96),
       let item = writeDataIntoDurableStorage(data, kind: "photo", extension: "jpg", suggestedName: "Camera photo.jpg") {
      finish([item])
    } else {
      finish([])
    }
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true)
    finish([])
  }

  private func writeDataIntoDurableStorage(_ data: Data, kind: String, extension ext: String, suggestedName: String) -> [String: Any]? {
    let manager = FileManager.default
    do {
      let directory = manager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("avira-media/imports", isDirectory: true)
      try manager.createDirectory(at: directory, withIntermediateDirectories: true)
      let destination = directory.appendingPathComponent("\(UUID().uuidString).\(ext)")
      try data.write(to: destination, options: .atomic)
      return [
        "uri": destination.absoluteString,
        "name": suggestedName,
        "mimeType": kind == "photo" ? "image/jpeg" : "application/octet-stream",
        "kind": kind,
        "sizeBytes": data.count,
      ]
    } catch {
      return nil
    }
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard !results.isEmpty else { finish([]); return }
    let group = DispatchGroup()
    let lock = NSLock()
    var imported: [[String: Any]] = []
    for result in results {
      let provider = result.itemProvider
      guard let typeIdentifier = provider.registeredTypeIdentifiers.first(where: { identifier in
        guard let type = UTType(identifier) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .movie)
      }), let type = UTType(typeIdentifier) else { continue }
      let kind = type.conforms(to: .movie) ? "video" : "photo"
      group.enter()
      provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { [weak self] url, _ in
        defer { group.leave() }
        guard let self, let url, let item = self.copyIntoDurableStorage(url, kind: kind, suggestedName: provider.suggestedName) else { return }
        lock.lock()
        imported.append(item)
        lock.unlock()
      }
    }
    group.notify(queue: .main) { self.finish(imported) }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let items = urls.compactMap { copyIntoDurableStorage($0, kind: "audio", suggestedName: $0.lastPathComponent) }
    finish(items)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish([])
  }

  private func copyIntoDurableStorage(_ source: URL, kind: String, suggestedName: String?) -> [String: Any]? {
    let manager = FileManager.default
    let accessed = source.startAccessingSecurityScopedResource()
    defer { if accessed { source.stopAccessingSecurityScopedResource() } }
    do {
      let directory = manager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("avira-media/imports", isDirectory: true)
      try manager.createDirectory(at: directory, withIntermediateDirectories: true)
      let ext = source.pathExtension.isEmpty
        ? (kind == "photo" ? "jpg" : kind == "video" ? "mov" : "m4a")
        : source.pathExtension
      let destination = directory.appendingPathComponent("\(UUID().uuidString).\(ext)")
      try manager.copyItem(at: source, to: destination)
      let attributes = try manager.attributesOfItem(atPath: destination.path)
      let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
      return [
        "uri": destination.absoluteString,
        "name": suggestedName ?? source.lastPathComponent,
        "mimeType": mime,
        "kind": kind,
        "sizeBytes": (attributes[.size] as? NSNumber)?.doubleValue ?? 0,
      ]
    } catch {
      return nil
    }
  }

  private func finish(_ items: [[String: Any]]) {
    let callback = resolve
    resolve = nil
    reject = nil
    Self.active = nil
    callback?(items)
  }

  private func finishFailure(code: String, message: String) {
    let callback = reject
    resolve = nil
    reject = nil
    Self.active = nil
    callback?(code, message, nil)
  }
}
