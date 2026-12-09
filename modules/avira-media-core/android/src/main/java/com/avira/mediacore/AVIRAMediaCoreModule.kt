package com.avira.mediacore

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaExtractor
import android.media.MediaFormat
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
 * Android native media adapter. Media3 Transformer for video/audio; AVIRAPhotoPipeline for photo.
 * Restored from main with photo methods added without removing video paths.
 */
@OptIn(UnstableApi::class)
class AVIRAMediaCoreModule : Module() {
  private val activeProxyTransformers = ConcurrentHashMap<String, Transformer>()
  private val activeExportTransformers = ConcurrentHashMap<String, Transformer>()
  private val cancelledProxyOperations = ConcurrentHashMap.newKeySet<String>()
  private val proxyOperationLocks = ConcurrentHashMap<String, Any>()
  private val cancelledExportOperations = ConcurrentHashMap.newKeySet<String>()

  override fun definition() = ModuleDefinition {
    Name("AVIRAMediaCore")
    Events("onProxyProgress", "onExportProgress")
    Function("getCapabilities") { getCapabilities() }
    AsyncFunction("renderPreview") { request: Map<String, Any?>, promise: Promise -> renderPreview(request, promise) }
    AsyncFunction("prepareProxy") { request: Map<String, Any?>, promise: Promise ->
      prepareProxy(request,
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
    AsyncFunction("exportProject") { request: Map<String, Any?>, promise: Promise -> exportProject(request, promise) }
    AsyncFunction("cancelExport") { operationId: String -> cancelExport(operationId) }
    AsyncFunction("probeMedia") { request: Map<String, Any?>, promise: Promise -> probeMedia(request, promise) }
    AsyncFunction("extractWaveformPeaks") { _: Map<String, Any?>, promise: Promise ->
      promise.resolve(mapOf("supported" to false, "reason" to "Waveform peak extraction is not implemented on Android in this build."))
    }
    AsyncFunction("buildComposition") { _: Map<String, Any?>, promise: Promise ->
      promise.resolve(mapOf("supported" to false, "durationUs" to 0L, "videoTrackCount" to 0, "audioTrackCount" to 0, "reason" to "Android composition preview building is not shipped in this build."))
    }
    Function("getPhotoCapabilities") { getPhotoCapabilities() }
    AsyncFunction("renderPhotoPreview") { request: Map<String, Any?>, promise: Promise -> renderPhotoPreview(request, promise) }
    AsyncFunction("renderPhotoFull") { request: Map<String, Any?>, promise: Promise -> renderPhotoFull(request, promise) }
    AsyncFunction("exportPhoto") { request: Map<String, Any?>, promise: Promise -> exportPhotoNative(request, promise) }
    AsyncFunction("cancelPhoto") { _: String -> }
  }

  class AVIRAMediaError(val aviraCode: String, val recoverable: Boolean, override val message: String) : IllegalStateException(message)

  fun getCapabilities(): Map<String, Boolean> = mapOf(
    "decoding" to true, "proxyGeneration" to true, "compositing" to false, "audioMixing" to false, "productionExport" to true,
  )

  private fun getPhotoCapabilities(): Map<String, Boolean> = mapOf(
    "preview" to true, "fullResolution" to true, "gpu" to false, "rawDecode" to false,
    "highBitDepth" to false, "displayP3" to false, "selective" to false, "layers" to false,
  )

  private fun renderPhotoPreview(request: Map<String, Any?>, promise: Promise) {
    Thread {
      try {
        val documentJson = request["documentJson"] as? String ?: throw AVIRAPhotoPipeline.PipelineException("invalid document")
        val maxDimension = (request["maxDimension"] as? Number)?.toInt() ?: 2048
        val quality = request["quality"] as? String ?: "preview"
        val context = appContext.reactContext ?: throw AVIRAMediaError("unavailable", true, "Android React context is unavailable.")
        val dir = File(context.cacheDir, "avira-photo-previews")
        val output = AVIRAPhotoPipeline.renderPreview(documentJson, maxDimension, quality, dir, context)
        promise.resolve(mapOf("uri" to output.uri, "width" to output.width, "height" to output.height, "bytes" to output.bytes, "colorSpace" to output.colorSpace))
      } catch (e: Exception) { promise.reject("preview_failed", e.message, e) }
    }.start()
  }

  private fun renderPhotoFull(request: Map<String, Any?>, promise: Promise) {
    Thread {
      try {
        val documentJson = request["documentJson"] as? String ?: throw AVIRAPhotoPipeline.PipelineException("invalid document")
        val context = appContext.reactContext ?: throw AVIRAMediaError("unavailable", true, "Android React context is unavailable.")
        val dir = File(context.cacheDir, "avira-photo-full")
        val output = AVIRAPhotoPipeline.renderFull(documentJson, dir, context)
        promise.resolve(mapOf("uri" to output.uri, "width" to output.width, "height" to output.height, "bytes" to output.bytes, "colorSpace" to output.colorSpace))
      } catch (e: Exception) { promise.reject("preview_failed", e.message, e) }
    }.start()
  }

  private fun exportPhotoNative(request: Map<String, Any?>, promise: Promise) {
    Thread {
      try {
        val documentJson = request["documentJson"] as? String ?: throw AVIRAPhotoPipeline.PipelineException("invalid document")
        val outputUri = request["outputUri"] as? String ?: throw AVIRAPhotoPipeline.PipelineException("output missing")
        val format = request["format"] as? String ?: "jpeg"
        val quality = (request["quality"] as? Number)?.toDouble() ?: 0.92
        val context = appContext.reactContext ?: throw AVIRAMediaError("unavailable", true, "Android React context is unavailable.")
        val path = exportPath(context, outputUri) ?: throw AVIRAMediaError("export_failed", true, "Photo export requires a resolvable local destination.")
        val output = AVIRAPhotoPipeline.exportPhoto(documentJson, format, quality, path, context)
        promise.resolve(mapOf("uri" to output.uri, "width" to output.width, "height" to output.height, "bytes" to output.bytes, "colorSpace" to output.colorSpace))
      } catch (e: Exception) { promise.reject("export_failed", e.message, e) }
    }.start()
  }

  private fun renderPreview(request: Map<String, Any?>, promise: Promise) {
    val sourceUri = request["sourceUri"] as? String
    val timeUs = (request["timeUs"] as? Number)?.toLong()
    if (sourceUri.isNullOrBlank() || timeUs == null) { promise.reject("preview_failed", "Preview request is missing sourceUri or timeUs.", null); return }
    val width = (request["width"] as? Number)?.toInt()?.coerceAtLeast(1) ?: 720
    val height = (request["height"] as? Number)?.toInt()?.coerceAtLeast(1) ?: 1280
    val retriever = MediaMetadataRetriever()
    try {
      val context = appContext.reactContext ?: throw AVIRAMediaError("unavailable", true, "Android React context is unavailable.")
      val uri = Uri.parse(sourceUri)
      if (uri.scheme.isNullOrBlank()) retriever.setDataSource(sourceUri) else retriever.setDataSource(context, uri)
      val source = retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST)
        ?: throw AVIRAMediaError("preview_failed", true, "Android could not decode the requested preview frame.")
      val scale = minOf(1f, minOf(width.toFloat() / source.width, height.toFloat() / source.height))
      val targetWidth = (source.width * scale).roundToInt().coerceAtLeast(1)
      val targetHeight = (source.height * scale).roundToInt().coerceAtLeast(1)
      val frame = if (targetWidth == source.width && targetHeight == source.height) source else Bitmap.createScaledBitmap(source, targetWidth, targetHeight, true)
      val output = File(context.cacheDir, "avira-preview-${UUID.randomUUID()}.jpg")
      FileOutputStream(output).use { stream -> if (!frame.compress(Bitmap.CompressFormat.JPEG, 88, stream)) throw AVIRAMediaError("preview_failed", true, "Android could not encode the preview frame.") }
      if (frame !== source) frame.recycle()
      source.recycle()
      promise.resolve(mapOf("frameUri" to output.toURI().toString(), "timeUs" to timeUs))
    } catch (error: Throwable) {
      val aviraError = error as? AVIRAMediaError
      promise.reject(aviraError?.aviraCode ?: "preview_failed", error.message, error)
    } finally { retriever.release() }
  }

  fun prepareProxy(request: Map<String, Any?>, onProgress: (Float) -> Unit, completion: (Result<Map<String, Any?>>) -> Unit) {
    val inputUri = request["inputUri"] as? String
    val outputUri = request["outputUri"] as? String
    val kind = request["kind"] as? String
    val operationId = request["operationId"] as? String
    if (inputUri.isNullOrBlank() || outputUri.isNullOrBlank() || kind.isNullOrBlank() || operationId.isNullOrBlank()) {
      completion(Result.failure(AVIRAMediaError("proxy_failed", true, "Proxy request is missing inputUri, outputUri, or kind."))); return
    }
    if (kind != "video" && kind != "audio" && kind != "photo") {
      completion(Result.failure(AVIRAMediaError("unavailable", true, "Unsupported Android proxy media kind: $kind."))); return
    }
    val maxWidth = (request["maxWidth"] as? Number)?.toInt()
    val maxHeight = (request["maxHeight"] as? Number)?.toInt()
    val context = appContext.reactContext ?: throw AVIRAMediaError("unavailable", true, "Android React context is unavailable.")
    val outputPath = exportPath(context, outputUri)
    if (outputPath == null) { completion(Result.failure(AVIRAMediaError("proxy_failed", true, "Android proxy generation requires a local file destination."))); return }
    File(outputPath).delete()
    val tempOutputPath = "$outputPath.avira-tmp"
    File(tempOutputPath).delete()
    if (kind == "photo") {
      preparePhotoProxy(context, inputUri, outputPath, maxWidth ?: 2048, maxHeight ?: 2048, operationId, onProgress, completion)
      return
    }
    val mediaItem = MediaItem.fromUri(inputUri)
    val videoEffects = if (kind == "video") {
      when {
        maxWidth != null && maxWidth > 0 && maxHeight != null && maxHeight > 0 ->
          listOf(Presentation.createForWidthAndHeight(maxWidth, maxHeight, Presentation.LAYOUT_SCALE_TO_FIT))
        maxHeight != null && maxHeight > 0 -> listOf(Presentation.createForHeight(maxHeight))
        else -> emptyList()
      }
    } else emptyList()
    val editedMediaItem = EditedMediaItem.Builder(mediaItem).setEffects(Effects(emptyList(), videoEffects)).build()
    val handler = Handler(Looper.getMainLooper())
    val progressHolder = ProgressHolder()
    lateinit var progressPoller: Runnable
    val transformer = Transformer.Builder(context)
      .setAudioMimeType(MimeTypes.AUDIO_AAC)
      .setVideoMimeType(MimeTypes.VIDEO_H264)
      .addListener(object : Transformer.Listener {
        override fun onCompleted(composition: androidx.media3.transformer.Composition, result: ExportResult) {
          handler.removeCallbacks(progressPoller)
          activeProxyTransformers.remove(operationId)
          if (cancelledProxyOperations.remove(operationId)) {
            File(tempOutputPath).delete()
            completion(Result.failure(AVIRAMediaError("cancelled", true, "Native proxy preparation was cancelled.")))
          } else if (File(tempOutputPath).length() <= 0L) {
            File(tempOutputPath).delete()
            completion(Result.failure(AVIRAMediaError("proxy_failed", true, "Android proxy export produced an empty output file.")))
          } else {
            File(outputPath).delete()
            if (!File(tempOutputPath).renameTo(File(outputPath))) {
              File(tempOutputPath).delete()
              completion(Result.failure(AVIRAMediaError("storage", true, "Android could not publish the validated proxy output."))); return
            }
            onProgress(1f)
            sendEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to 1f))
            completion(Result.success(mapOf("proxyUri" to File(outputPath).toURI().toString())))
          }
        }
        override fun onError(composition: androidx.media3.transformer.Composition, result: ExportResult, exception: ExportException) {
          handler.removeCallbacks(progressPoller)
          activeProxyTransformers.remove(operationId)
          val cancelled = cancelledProxyOperations.remove(operationId)
          File(tempOutputPath).delete()
          completion(Result.failure(AVIRAMediaError(if (cancelled) "cancelled" else "proxy_failed", true, if (cancelled) "Native proxy preparation was cancelled." else exception.message ?: "Android proxy export failed.")))
        }
      }).build()
    progressPoller = object : Runnable {
      override fun run() {
        val state = transformer.getProgress(progressHolder)
        if (state != Transformer.PROGRESS_STATE_NOT_STARTED) {
          val progress = progressHolder.progress / 100f
          onProgress(progress)
          sendEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to progress))
        }
        if (state != Transformer.PROGRESS_STATE_NOT_STARTED && state != Transformer.PROGRESS_STATE_UNAVAILABLE) handler.postDelayed(this, 500L)
      }
    }
    activeProxyTransformers[operationId] = transformer
    if (cancelledProxyOperations.remove(operationId)) {
      activeProxyTransformers.remove(operationId)
      completion(Result.failure(AVIRAMediaError("cancelled", true, "Native proxy preparation was cancelled."))); return
    }
    transformer.start(editedMediaItem, tempOutputPath)
    handler.post(progressPoller)
  }

  private fun preparePhotoProxy(context: android.content.Context, inputUri: String, outputPath: String, maxWidth: Int, maxHeight: Int, operationId: String, onProgress: (Float) -> Unit, completion: (Result<Map<String, Any?>>) -> Unit) {
    val operationLock = proxyOperationLocks.computeIfAbsent(operationId) { Any() }
    val temporaryOutput = File("$outputPath.$operationId.avira-tmp")
    Thread {
      var decoded: Bitmap? = null
      var resized: Bitmap? = null
      try {
        fun checkCancelled() {
          if (synchronized(operationLock) { cancelledProxyOperations.contains(operationId) }) {
            throw AVIRAMediaError("cancelled", true, "Native photo proxy preparation was cancelled.")
          }
        }
        checkCancelled()
        onProgress(0.1f)
        val uri = Uri.parse(inputUri)
        fun openSource() = when (uri.scheme) {
          "content" -> context.contentResolver.openInputStream(uri)
          "file" -> uri.path?.let { FileInputStream(File(it)) }
          null -> FileInputStream(File(inputUri))
          else -> context.contentResolver.openInputStream(uri)
        } ?: throw AVIRAMediaError("proxy_failed", true, "Android could not open the source photo.")
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        openSource().use { BitmapFactory.decodeStream(it, null, bounds) }
        checkCancelled()
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw AVIRAMediaError("proxy_failed", true, "Android could not read the source photo dimensions.")
        val options = BitmapFactory.Options()
        var sampleSize = 1
        while (bounds.outWidth / (sampleSize * 2) >= maxWidth || bounds.outHeight / (sampleSize * 2) >= maxHeight) sampleSize *= 2
        options.inSampleSize = sampleSize
        decoded = openSource().use { BitmapFactory.decodeStream(it, null, options) } ?: throw AVIRAMediaError("proxy_failed", true, "Android could not decode the source photo.")
        checkCancelled()
        val scale = minOf(1f, minOf(maxWidth.toFloat() / decoded!!.width, maxHeight.toFloat() / decoded!!.height))
        val targetWidth = (decoded!!.width * scale).roundToInt().coerceAtLeast(1)
        val targetHeight = (decoded!!.height * scale).roundToInt().coerceAtLeast(1)
        resized = if (targetWidth == decoded!!.width && targetHeight == decoded!!.height) decoded else Bitmap.createScaledBitmap(decoded!!, targetWidth, targetHeight, true)
        checkCancelled()
        temporaryOutput.parentFile?.mkdirs()
        FileOutputStream(temporaryOutput).use { stream ->
          if (!resized!!.compress(Bitmap.CompressFormat.JPEG, 88, stream)) {
            throw AVIRAMediaError("proxy_failed", true, "Android could not encode the photo proxy.")
          }
        }
        checkCancelled()
        val published = synchronized(operationLock) {
          if (cancelledProxyOperations.contains(operationId)) {
            false
          } else {
            if (!temporaryOutput.isFile || temporaryOutput.length() <= 0L) {
              throw AVIRAMediaError("proxy_failed", true, "Android photo proxy encoding produced an empty output file.")
            }
            if (File(outputPath).exists() && !File(outputPath).delete()) {
              throw AVIRAMediaError("storage", true, "Android could not replace the proxy output.")
            }
            if (!temporaryOutput.renameTo(File(outputPath))) {
              throw AVIRAMediaError("storage", true, "Android could not publish the validated photo proxy.")
            }
            true
          }
        }
        if (!published) throw AVIRAMediaError("cancelled", true, "Native photo proxy preparation was cancelled.")
        onProgress(1f)
        sendEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to 1f))
        completion(Result.success(mapOf("proxyUri" to File(outputPath).toURI().toString())))
      } catch (error: Throwable) {
        temporaryOutput.delete()
        val aviraError = error as? AVIRAMediaError
        completion(Result.failure(aviraError ?: AVIRAMediaError("proxy_failed", true, error.message ?: "Android photo proxy generation failed.")))
      } finally {
        temporaryOutput.delete()
        synchronized(operationLock) { cancelledProxyOperations.remove(operationId) }
        proxyOperationLocks.remove(operationId, operationLock)
        if (resized != null && resized !== decoded) resized?.recycle()
        decoded?.recycle()
      }
    }.start()
  }

  private fun cancelProxy(operationId: String) {
    val operationLock = proxyOperationLocks.computeIfAbsent(operationId) { Any() }
    synchronized(operationLock) { cancelledProxyOperations.add(operationId) }
    activeProxyTransformers[operationId]?.cancel()
  }

  private fun exportProject(request: Map<String, Any?>, promise: Promise) {
    val sourceUri = request["sourceUri"] as? String
    val outputUri = request["outputUri"] as? String
    val operationId = request["operationId"] as? String
    if (sourceUri.isNullOrBlank() || outputUri.isNullOrBlank() || operationId.isNullOrBlank()) {
      promise.reject("export_failed", "Export request is missing sourceUri, outputUri, or operationId.", null); return
    }
    if ((request["format"] as? String ?: "mp4") != "mp4") {
      promise.reject("export_failed", "Android production export currently supports MP4 output only.", null); return
    }
    val context = appContext.reactContext
    if (context == null) { promise.reject("unavailable", "Android React context is unavailable.", null); return }
    val outputPath = exportPath(context, outputUri)
    if (outputPath == null) { promise.reject("export_failed", "Android production export requires a local file destination.", null); return }
    val tempOutputPath = "$outputPath.avira-tmp"
    File(tempOutputPath).delete()
    val sourceStartUs = (request["sourceStartUs"] as? Number)?.toLong() ?: 0L
    val sourceEndUs = (request["sourceEndUs"] as? Number)?.toLong()
    val clipping = MediaItem.ClippingConfiguration.Builder()
      .setStartPositionMs(sourceStartUs / 1_000L)
      .apply { if (sourceEndUs != null && sourceEndUs > sourceStartUs) setEndPositionMs(sourceEndUs / 1_000L) }
      .build()
    val mediaItem = MediaItem.Builder().setUri(sourceUri).setClippingConfiguration(clipping).build()
    val width = (request["width"] as? Number)?.toInt() ?: 0
    val height = (request["height"] as? Number)?.toInt() ?: 0
    val frameRate = (request["frameRate"] as? Number)?.toInt() ?: 0
    if (width <= 0 || height <= 0 || frameRate <= 0) { promise.reject("export_failed", "Export width, height, and frameRate must be positive.", null); return }
    val videoEffects = listOf(Presentation.createForWidthAndHeight(width, height, Presentation.LAYOUT_SCALE_TO_FIT))
    val quality = request["quality"] as? String ?: "high"
    val includeAudio = request["includeAudio"] as? Boolean ?: true
    val targetBitrate = requestedVideoBitrate(width, height, frameRate, quality)
    val encoderFactory = DefaultEncoderFactory.Builder(context)
      .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(targetBitrate).build()).build()
    val editedMediaItem = EditedMediaItem.Builder(mediaItem).setFrameRate(frameRate).setRemoveAudio(!includeAudio).setEffects(Effects(emptyList(), videoEffects)).build()
    val handler = Handler(Looper.getMainLooper()); val progressHolder = ProgressHolder()
    lateinit var progressPoller: Runnable
    val transformer = Transformer.Builder(context).setEncoderFactory(encoderFactory)
      .addListener(object : Transformer.Listener {
        override fun onCompleted(composition: androidx.media3.transformer.Composition, result: ExportResult) {
          handler.removeCallbacks(progressPoller)
          activeExportTransformers.remove(operationId)
          if (cancelledExportOperations.remove(operationId)) {
            File(tempOutputPath).delete(); promise.reject("cancelled", "Native production export was cancelled.", null)
          } else if (File(tempOutputPath).length() <= 0L) {
            File(tempOutputPath).delete(); promise.reject("export_failed", "Android export produced an empty output file.", null)
          } else {
            File(outputPath).delete()
            if (!File(tempOutputPath).renameTo(File(outputPath))) {
              File(tempOutputPath).delete(); promise.reject("storage", "Android could not publish the validated export output.", null); return
            }
            sendEvent("onExportProgress", mapOf("operationId" to operationId, "progress" to 1f))
            promise.resolve(mapOf("outputUri" to File(outputPath).toURI().toString(), "width" to width, "height" to height, "frameRateCeiling" to frameRate))
          }
        }
        override fun onError(composition: androidx.media3.transformer.Composition, result: ExportResult, exception: ExportException) {
          handler.removeCallbacks(progressPoller)
          activeExportTransformers.remove(operationId)
          val cancelled = cancelledExportOperations.remove(operationId)
          File(tempOutputPath).delete()
          promise.reject(if (cancelled) "cancelled" else "export_failed", if (cancelled) "Native production export was cancelled." else exception.message ?: "Android production export failed.", exception)
        }
      }).build()
    progressPoller = object : Runnable {
      override fun run() {
        val state = transformer.getProgress(progressHolder)
        if (state != Transformer.PROGRESS_STATE_NOT_STARTED) sendEvent("onExportProgress", mapOf("operationId" to operationId, "progress" to progressHolder.progress / 100f))
        if (state != Transformer.PROGRESS_STATE_NOT_STARTED && state != Transformer.PROGRESS_STATE_UNAVAILABLE) handler.postDelayed(this, 500L)
      }
    }
    activeExportTransformers[operationId] = transformer
    if (cancelledExportOperations.remove(operationId)) {
      activeExportTransformers.remove(operationId); promise.reject("cancelled", "Native production export was cancelled.", null); return
    }
    transformer.start(editedMediaItem, tempOutputPath)
    handler.post(progressPoller)
  }

  private fun cancelExport(operationId: String) {
    cancelledExportOperations.add(operationId)
    activeExportTransformers[operationId]?.cancel()
  }

  private fun probeMedia(request: Map<String, Any?>, promise: Promise) {
    val sourceUri = request["sourceUri"] as? String
    if (sourceUri.isNullOrBlank()) { promise.reject("probe_failed", "probeMedia requires sourceUri.", null); return }
    val retriever = MediaMetadataRetriever()
    try {
      val context = appContext.reactContext ?: throw AVIRAMediaError("unavailable", true, "Android React context is unavailable.")
      val uri = Uri.parse(sourceUri)
      if (uri.scheme.isNullOrBlank()) retriever.setDataSource(sourceUri) else retriever.setDataSource(context, uri)
      val durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
      val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
      val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
      promise.resolve(mapOf("durationUs" to durationMs * 1000L, "width" to width, "height" to height, "hasVideo" to (width > 0 && height > 0), "hasAudio" to (retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes")))
    } catch (error: Throwable) {
      val aviraError = error as? AVIRAMediaError
      promise.reject(aviraError?.aviraCode ?: "probe_failed", error.message, error)
    } finally { retriever.release() }
  }

  private fun requestedVideoBitrate(width: Int, height: Int, frameRate: Int, quality: String): Int {
    val pixels = width.toLong() * height.toLong()
    val base = when (quality) {
      "balanced" -> 0.08
      "maximum" -> 0.18
      else -> 0.12
    }
    return (pixels * frameRate * base).toInt().coerceIn(1_000_000, 40_000_000)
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
