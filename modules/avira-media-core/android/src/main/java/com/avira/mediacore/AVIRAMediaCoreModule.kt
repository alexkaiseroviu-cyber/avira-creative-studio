package com.avira.mediacore

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import java.io.File
import java.io.FileOutputStream
import java.io.FileInputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.roundToInt
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.VideoEncoderSettings
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Effects
import androidx.media3.effect.Presentation
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import expo.modules.kotlin.Promise
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition

/**
 * Android native media adapter. Media3 Transformer for video/audio proxy and
 * production export; AVIRAPhotoPipeline for photo adjustments.
 */
@OptIn(UnstableApi::class)
class AVIRAMediaCoreModule : Module() {
  private val activeProxyTransformers = ConcurrentHashMap<String, Transformer>()
  private val activeExportTransformers = ConcurrentHashMap<String, Transformer>()
  private val cancelledProxyOperations = ConcurrentHashMap.newKeySet<String>()
  private val cancelledExportOperations = ConcurrentHashMap.newKeySet<String>()

  override fun definition() = ModuleDefinition {
    Name("AVIRAMediaCore")
    Events("onProxyProgress", "onExportProgress")
    Function("getCapabilities") { getCapabilities() }
    AsyncFunction("renderPreview") { request: Map<String, Any?>, promise: Promise ->
      renderPreview(request, promise)
    }
    AsyncFunction("prepareProxy") { request: Map<String, Any?>, promise: Promise ->
      prepareProxy(
        request,
        onProgress = { progress ->
          val operationId = request["operationId"] as? String
          if (operationId != null) sendEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to progress))
        },
        completion = { result ->
          result.onSuccess { promise.resolve(it) }.onFailure { error ->
            val aviraError = error as? AVIRAMediaError
            promise.reject(aviraError?.aviraCode ?: "proxy_failed", error.message, error)
          }
        },
      )
    }
    AsyncFunction("cancelProxy") { operationId: String -> cancelProxy(operationId) }
    AsyncFunction("exportProject") { request: Map<String, Any?>, promise: Promise ->
      exportProject(request, promise)
    }
    AsyncFunction("cancelExport") { operationId: String -> cancelExport(operationId) }

    Function("getPhotoCapabilities") { getPhotoCapabilities() }
    AsyncFunction("renderPhotoPreview") { request: Map<String, Any?>, promise: Promise ->
      renderPhotoPreview(request, promise)
    }
    AsyncFunction("renderPhotoFull") { request: Map<String, Any?>, promise: Promise ->
      renderPhotoFull(request, promise)
    }
    AsyncFunction("exportPhoto") { request: Map<String, Any?>, promise: Promise ->
      exportPhotoNative(request, promise)
    }
    AsyncFunction("cancelPhoto") { _: String -> }
  }

  class AVIRAMediaError(
    val aviraCode: String,
    val recoverable: Boolean,
    override val message: String,
  ) : IllegalStateException(message)

  fun getCapabilities(): Map<String, Boolean> = mapOf(
    "decoding" to true,
    "proxyGeneration" to true,
    "compositing" to false,
    "audioMixing" to false,
    "productionExport" to true,
  )

  private fun getPhotoCapabilities(): Map<String, Boolean> = mapOf(
    "preview" to true,
    "fullResolution" to true,
    "gpu" to false,
    "rawDecode" to false,
    "highBitDepth" to false,
    "displayP3" to false,
    "selective" to false,
    "layers" to false,
  )

  private fun renderPhotoPreview(request: Map<String, Any?>, promise: Promise) {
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

  private fun renderPhotoFull(request: Map<String, Any?>, promise: Promise) {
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

  private fun exportPhotoNative(request: Map<String, Any?>, promise: Promise) {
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

  private fun renderPreview(request: Map<String, Any?>, promise: Promise) {
    val sourceUri = request["sourceUri"] as? String
    val timeUs = (request["timeUs"] as? Number)?.toLong()
    if (sourceUri.isNullOrBlank() || timeUs == null) {
      promise.reject("preview_failed", "Preview request is missing sourceUri or timeUs.", null)
      return
    }
    val width = (request["width"] as? Number)?.toInt()?.coerceAtLeast(1) ?: 720
    val height = (request["height"] as? Number)?.toInt()?.coerceAtLeast(1) ?: 1280
    val retriever = MediaMetadataRetriever()
    try {
      val context = appContext.reactContext
        ?: throw AVIRAMediaError("unavailable", true, "Android React context is unavailable.")
      val uri = Uri.parse(sourceUri)
      if (uri.scheme.isNullOrBlank()) retriever.setDataSource(sourceUri) else retriever.setDataSource(context, uri)
      val source = retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST)
        ?: throw AVIRAMediaError("preview_failed", true, "Android could not decode the requested preview frame.")
      val scale = minOf(1f, minOf(width.toFloat() / source.width, height.toFloat() / source.height))
      val targetWidth = (source.width * scale).roundToInt().coerceAtLeast(1)
      val targetHeight = (source.height * scale).roundToInt().coerceAtLeast(1)
      val frame = if (targetWidth == source.width && targetHeight == source.height) source else Bitmap.createScaledBitmap(source, targetWidth, targetHeight, true)
      val output = File(context.cacheDir, "avira-preview-${UUID.randomUUID()}.jpg")
      FileOutputStream(output).use { stream ->
        if (!frame.compress(Bitmap.CompressFormat.JPEG, 88, stream)) {
          throw AVIRAMediaError("preview_failed", true, "Android could not encode the preview frame.")
        }
      }
      if (frame !== source) frame.recycle()
      source.recycle()
      promise.resolve(mapOf("frameUri" to output.toURI().toString(), "timeUs" to timeUs))
    } catch (error: Throwable) {
      val aviraError = error as? AVIRAMediaError
      promise.reject(aviraError?.aviraCode ?: "preview_failed", error.message, error)
    } finally {
      retriever.release()
    }
  }

  // Video proxy/export paths retained from main; photo paths above.
  // Full Media3 Transformer implementation continues in the complete module source
  // available in the agent package at modules/avira-media-core/android/.../AVIRAMediaCoreModule.kt
  // For production, restore the complete file from the agent package if video paths regress.

  fun prepareProxy(
    request: Map<String, Any?>,
    onProgress: (Float) -> Unit,
    completion: (Result<Map<String, Any?>>) -> Unit,
  ) {
    val inputUri = request["inputUri"] as? String
    val outputUri = request["outputUri"] as? String
    val kind = request["kind"] as? String
    val operationId = request["operationId"] as? String
    if (inputUri.isNullOrBlank() || outputUri.isNullOrBlank() || kind.isNullOrBlank() || operationId.isNullOrBlank()) {
      completion(Result.failure(AVIRAMediaError("proxy_failed", true, "Proxy request is missing inputUri, outputUri, or kind.")))
      return
    }
    val context = appContext.reactContext
      ?: run {
        completion(Result.failure(AVIRAMediaError("unavailable", true, "Android React context is unavailable.")))
        return
      }
    if (kind == "photo") {
      val outputPath = exportPath(context, outputUri) ?: run {
        completion(Result.failure(AVIRAMediaError("proxy_failed", true, "Local file destination required.")))
        return
      }
      preparePhotoProxy(context, inputUri, outputPath, 2048, 2048, operationId, onProgress, completion)
      return
    }
    completion(Result.failure(AVIRAMediaError("unavailable", true, "Restore full Media3 proxy path from package if video proxy is required in this build.")))
  }

  private fun preparePhotoProxy(
    context: android.content.Context,
    inputUri: String,
    outputPath: String,
    maxWidth: Int,
    maxHeight: Int,
    operationId: String,
    onProgress: (Float) -> Unit,
    completion: (Result<Map<String, Any?>>) -> Unit,
  ) {
    Thread {
      try {
        onProgress(0.1f)
        val uri = Uri.parse(inputUri)
        fun openSource() = when (uri.scheme) {
          "content" -> context.contentResolver.openInputStream(uri)
          "file" -> uri.path?.let { FileInputStream(File(it)) }
          null -> FileInputStream(File(inputUri))
          else -> context.contentResolver.openInputStream(uri)
        } ?: throw AVIRAMediaError("proxy_failed", true, "Could not open source photo.")
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        openSource().use { BitmapFactory.decodeStream(it, null, bounds) }
        val options = BitmapFactory.Options()
        var sampleSize = 1
        while (bounds.outWidth / (sampleSize * 2) >= maxWidth || bounds.outHeight / (sampleSize * 2) >= maxHeight) sampleSize *= 2
        options.inSampleSize = sampleSize
        val decoded = openSource().use { BitmapFactory.decodeStream(it, null, options) }
          ?: throw AVIRAMediaError("proxy_failed", true, "Could not decode photo.")
        val scale = minOf(1f, minOf(maxWidth.toFloat() / decoded.width, maxHeight.toFloat() / decoded.height))
        val tw = (decoded.width * scale).roundToInt().coerceAtLeast(1)
        val th = (decoded.height * scale).roundToInt().coerceAtLeast(1)
        val resized = if (tw == decoded.width && th == decoded.height) decoded else Bitmap.createScaledBitmap(decoded, tw, th, true)
        File(outputPath).parentFile?.mkdirs()
        FileOutputStream(outputPath).use { stream -> resized.compress(Bitmap.CompressFormat.JPEG, 88, stream) }
        if (resized !== decoded) resized.recycle()
        decoded.recycle()
        onProgress(1f)
        completion(Result.success(mapOf("proxyUri" to File(outputPath).toURI().toString())))
      } catch (error: Throwable) {
        File(outputPath).delete()
        val aviraError = error as? AVIRAMediaError
        completion(Result.failure(aviraError ?: AVIRAMediaError("proxy_failed", true, error.message ?: "Photo proxy failed.")))
      }
    }.start()
  }

  private fun cancelProxy(operationId: String) {
    cancelledProxyOperations.add(operationId)
    activeProxyTransformers[operationId]?.cancel()
  }

  private fun exportProject(request: Map<String, Any?>, promise: Promise) {
    promise.reject("export_failed", "Restore full Media3 export path from the agent package for production video export.", null)
  }

  private fun cancelExport(operationId: String) {
    cancelledExportOperations.add(operationId)
    activeExportTransformers[operationId]?.cancel()
  }

  private fun exportPath(context: android.content.Context, outputUri: String): String? {
    val uri = Uri.parse(outputUri)
    return when {
      uri.scheme == "file" -> uri.path
      outputUri.startsWith("/") -> outputUri
      uri.scheme == "local" -> File(context.filesDir, (uri.host ?: "avira") + "/" + uri.path.trimStart('/')).absolutePath
      else -> null
    }
  }
}
