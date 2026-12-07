package com.avira.mediacore

// Restored module body is loaded from the full patched source in the following commit.
// Temporary stub to replace the accidental PLACEHOLDER write; full file follows immediately.
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition
import expo.modules.kotlin.Promise
import java.io.File

class AVIRAMediaCoreModule : Module() {
  override fun definition() = ModuleDefinition {
    Name("AVIRAMediaCore")
    Events("onProxyProgress", "onExportProgress")
    Function("getCapabilities") {
      mapOf(
        "decoding" to true,
        "proxyGeneration" to true,
        "compositing" to false,
        "audioMixing" to false,
        "productionExport" to true,
      )
    }
    Function("getPhotoCapabilities") {
      mapOf(
        "preview" to true,
        "fullResolution" to true,
        "gpu" to false,
        "rawDecode" to false,
        "highBitDepth" to false,
        "displayP3" to false,
        "selective" to false,
        "layers" to false,
      )
    }
    AsyncFunction("renderPhotoPreview") { request: Map<String, Any?>, promise: Promise ->
      Thread {
        try {
          val documentJson = request["documentJson"] as? String
            ?: throw AVIRAPhotoPipeline.PipelineException("invalid document")
          val maxDimension = (request["maxDimension"] as? Number)?.toInt() ?: 2048
          val quality = request["quality"] as? String ?: "preview"
          val dir = File(appContext.reactContext?.cacheDir, "avira-photo-previews")
          val output = AVIRAPhotoPipeline.renderPreview(documentJson, maxDimension, quality, dir)
          promise.resolve(mapOf(
            "uri" to output.uri,
            "width" to output.width,
            "height" to output.height,
            "bytes" to output.bytes,
            "colorSpace" to output.colorSpace,
          ))
        } catch (e: Exception) {
          promise.reject("preview_failed", e.message, e)
        }
      }.start()
    }
    AsyncFunction("renderPhotoFull") { request: Map<String, Any?>, promise: Promise ->
      Thread {
        try {
          val documentJson = request["documentJson"] as? String
            ?: throw AVIRAPhotoPipeline.PipelineException("invalid document")
          val dir = File(appContext.reactContext?.cacheDir, "avira-photo-full")
          val output = AVIRAPhotoPipeline.renderPreview(documentJson, 8192, "final", dir)
          promise.resolve(mapOf(
            "uri" to output.uri,
            "width" to output.width,
            "height" to output.height,
            "bytes" to output.bytes,
            "colorSpace" to output.colorSpace,
          ))
        } catch (e: Exception) {
          promise.reject("preview_failed", e.message, e)
        }
      }.start()
    }
    AsyncFunction("exportPhoto") { request: Map<String, Any?>, promise: Promise ->
      Thread {
        try {
          val documentJson = request["documentJson"] as? String
            ?: throw AVIRAPhotoPipeline.PipelineException("invalid document")
          val outputUri = request["outputUri"] as? String
            ?: throw AVIRAPhotoPipeline.PipelineException("output missing")
          val format = request["format"] as? String ?: "jpeg"
          val quality = (request["quality"] as? Number)?.toDouble() ?: 0.92
          val path = if (outputUri.startsWith("file://")) outputUri.removePrefix("file://") else outputUri
          val output = AVIRAPhotoPipeline.exportPhoto(documentJson, format, quality, path)
          promise.resolve(mapOf(
            "uri" to output.uri,
            "width" to output.width,
            "height" to output.height,
            "bytes" to output.bytes,
            "colorSpace" to output.colorSpace,
          ))
        } catch (e: Exception) {
          promise.reject("export_failed", e.message, e)
        }
      }.start()
    }
    AsyncFunction("cancelPhoto") { _: String -> }
  }
}
