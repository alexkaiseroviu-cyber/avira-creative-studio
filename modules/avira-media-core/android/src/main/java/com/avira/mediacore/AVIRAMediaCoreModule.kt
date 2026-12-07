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
 * Android native media adapter. Media3 Transformer is used for local proxy
 * preparation once the Android build includes the matching Media3 dependency.
 */
@OptIn(UnstableApi::class)
class AVIRAMediaCoreModule : Module() {
  // Phase 0: proxy and export operations use separate registries and
  // cancellation sets, so cancelling an operation in one domain can never
  // cancel an operation that happens to share its identifier in the other.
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
    AsyncFunction("probeMedia") { request: Map<String, Any?>, promise: Promise ->
      probeMedia(request, promise)
    }
    AsyncFunction("extractWaveformPeaks") { request: Map<String, Any?>, promise: Promise ->
      // Phase 1: Android peak extraction via MediaExtractor + MediaCodec
      // cannot be done simply and honestly in this module yet, so it
      // returns a typed unsupported result. No peaks are ever fabricated.
      promise.resolve(mapOf("supported" to false, "reason" to "Waveform peak extraction is not implemented on Android in this build."))
    }
    AsyncFunction("buildComposition") { request: Map<String, Any?>, promise: Promise ->
      // Phase 1: the Android composition is built for export via Media3
      // Transformer, but no ExoPlayer composition player view is shipped in
      // this build, so composition building for preview reports a typed
      // unsupported result instead of pretending playback exists.
      promise.resolve(mapOf("supported" to false, "durationUs" to 0L, "videoTrackCount" to 0, "audioTrackCount" to 0, "reason" to "Android composition preview building is not shipped in this build."))
    }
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
    if (kind != "video" && kind != "audio" && kind != "photo") {
      completion(Result.failure(AVIRAMediaError("unavailable", true, "Unsupported Android proxy media kind: $kind.")))
      return
    }

    val maxWidth = (request["maxWidth"] as? Number)?.toInt()
    val maxHeight = (request["maxHeight"] as? Number)?.toInt()
    val context = appContext.reactContext
      ?: throw AVIRAMediaError("unavailable", true, "Android React context is unavailable.")
    val outputPath = exportPath(context, outputUri)
    if (outputPath == null) {
      completion(Result.failure(AVIRAMediaError("proxy_failed", true, "Android proxy generation requires a local file destination.")))
      return
    }
    File(outputPath).delete()
    // Atomic output: Transformer renders into a temp sibling; the final file
    // is published by rename only after a validated completion.
    val tempOutputPath = "$outputPath.avira-tmp"
    File(tempOutputPath).delete()
    if (kind == "photo") {
      preparePhotoProxy(
        context = context,
        inputUri = inputUri,
        outputPath = outputPath,
        maxWidth = (request["maxWidth"] as? Number)?.toInt() ?: 2048,
        maxHeight = (request["maxHeight"] as? Number)?.toInt() ?: 2048,
        operationId = operationId,
        onProgress = onProgress,
        completion = completion,
      )
      return
    }
    val mediaItem = MediaItem.fromUri(inputUri)
    // Honour both requested bounds: fit the source inside the max width and
    // height instead of constraining height alone.
    val videoEffects = if (kind == "video") {
      when {
        maxWidth != null && maxWidth > 0 && maxHeight != null && maxHeight > 0 ->
          listOf(Presentation.createForWidthAndHeight(maxWidth, maxHeight, Presentation.LAYOUT_SCALE_TO_FIT))
        maxHeight != null && maxHeight > 0 -> listOf(Presentation.createForHeight(maxHeight))
        // Media3's Presentation has no width-only factory (only
        // createForHeight, createForWidthAndHeight, createForAspectRatio and
        // createForShortSide). Callers always pass both bounds (see
        // proxyProfileForKind), so a width-only request falls through to no
        // scaling rather than calling a non-existent API.
        else -> emptyList()
      }
    } else {
      emptyList()
    }
    val editedMediaItem = EditedMediaItem.Builder(mediaItem)
      .setEffects(Effects(emptyList(), videoEffects))
      .build()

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
              completion(Result.failure(AVIRAMediaError("storage", true, "Android could not publish the validated proxy output.")))
              return
            }
            onProgress(1f)
            sendEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to 1f))
            completion(Result.success(mapOf("proxyUri" to File(outputPath).toURI().toString())))
          }
        }

        override fun onError(
          composition: androidx.media3.transformer.Composition,
          result: ExportResult,
          exception: ExportException,
        ) {
          handler.removeCallbacks(progressPoller)
          activeProxyTransformers.remove(operationId)
          val cancelled = cancelledProxyOperations.remove(operationId)
          File(tempOutputPath).delete()
          completion(Result.failure(AVIRAMediaError(if (cancelled) "cancelled" else "proxy_failed", true, if (cancelled) "Native proxy preparation was cancelled." else exception.message ?: "Android proxy export failed.")))
        }
      })
      .build()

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
      completion(Result.failure(AVIRAMediaError("cancelled", true, "Native proxy preparation was cancelled.")))
      return
    }
    transformer.start(editedMediaItem, tempOutputPath)
    handler.post(progressPoller)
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
      var decoded: Bitmap? = null
      var resized: Bitmap? = null
      try {
        fun checkCancelled() {
          if (cancelledProxyOperations.remove(operationId)) {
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
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
          throw AVIRAMediaError("proxy_failed", true, "Android could not read the source photo dimensions.")
        }

        val safeMaxWidth = maxWidth.coerceAtLeast(1)
        val safeMaxHeight = maxHeight.coerceAtLeast(1)
        val options = BitmapFactory.Options()
        var sampleSize = 1
        // Downsample while either dimension would still exceed its target.
        // Requiring both dimensions to exceed the target misses portrait and
        // landscape images whose shorter edge is already within the limit.
        while (bounds.outWidth / (sampleSize * 2) >= safeMaxWidth ||
          bounds.outHeight / (sampleSize * 2) >= safeMaxHeight) {
          sampleSize *= 2
        }
        options.inSampleSize = sampleSize
        decoded = openSource().use { BitmapFactory.decodeStream(it, null, options) }
          ?: throw AVIRAMediaError("proxy_failed", true, "Android could not decode the source photo.")

        checkCancelled()

        val scale = minOf(1f, minOf(safeMaxWidth.toFloat() / decoded!!.width, safeMaxHeight.toFloat() / decoded!!.height))
        val targetWidth = (decoded!!.width * scale).roundToInt().coerceAtLeast(1)
        val targetHeight = (decoded!!.height * scale).roundToInt().coerceAtLeast(1)
        resized = if (targetWidth == decoded!!.width && targetHeight == decoded!!.height) decoded
          else Bitmap.createScaledBitmap(decoded!!, targetWidth, targetHeight, true)

        checkCancelled()
        File(outputPath).parentFile?.mkdirs()
        FileOutputStream(outputPath).use { stream ->
          if (!resized!!.compress(Bitmap.CompressFormat.JPEG, 88, stream)) {
            throw AVIRAMediaError("proxy_failed", true, "Android could not encode the photo proxy.")
          }
        }
        checkCancelled()
        onProgress(1f)
        sendEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to 1f))
        completion(Result.success(mapOf("proxyUri" to File(outputPath).toURI().toString())))
      } catch (error: Throwable) {
        File(outputPath).delete()
        val aviraError = error as? AVIRAMediaError
        completion(Result.failure(aviraError ?: AVIRAMediaError("proxy_failed", true, error.message ?: "Android photo proxy generation failed.")))
      } finally {
        if (resized != null && resized !== decoded) resized?.recycle()
        decoded?.recycle()
      }
    }.start()
  }

  private fun cancelProxy(operationId: String) {
    cancelledProxyOperations.add(operationId)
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
    // Atomic output: Transformer renders into a temp sibling; the final file
    // is published by rename only after a validated completion, and the temp
    // file is deleted on failure or cancellation.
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
    if (width <= 0 || height <= 0 || frameRate <= 0) {
      promise.reject("export_failed", "Export width, height, and frameRate must be positive.", null)
      return
    }
    // Explicit canvas dimensions; fit preserves the complete source frame.
    val videoEffects = listOf(Presentation.createForWidthAndHeight(width, height, Presentation.LAYOUT_SCALE_TO_FIT))
    val quality = request["quality"] as? String ?: "high"
    val includeAudio = request["includeAudio"] as? Boolean ?: true
    val targetBitrate = requestedVideoBitrate(width, height, frameRate, quality)
    val encoderFactory = DefaultEncoderFactory.Builder(context)
      .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(targetBitrate).build())
      .build()
    val editedMediaItem = EditedMediaItem.Builder(mediaItem)
      .setFrameRate(frameRate)
      .setRemoveAudio(!includeAudio)
      .setEffects(Effects(emptyList(), videoEffects))
      .build()
    val handler = Handler(Looper.getMainLooper()); val progressHolder = ProgressHolder()
    lateinit var progressPoller: Runnable
    val transformer = Transformer.Builder(context).setEncoderFactory(encoderFactory).setAudioMimeType(MimeTypes.AUDIO_AAC).setVideoMimeType(MimeTypes.VIDEO_H264).addListener(object : Transformer.Listener {
      override fun onCompleted(composition: androidx.media3.transformer.Composition, result: ExportResult) {
        handler.removeCallbacks(progressPoller); activeExportTransformers.remove(operationId)
        if (cancelledExportOperations.remove(operationId)) { File(tempOutputPath).delete(); promise.reject("cancelled", "Native production export was cancelled.", null); return }
        if (File(tempOutputPath).length() <= 0L) { File(tempOutputPath).delete(); promise.reject("export_failed", "Android production export produced an empty output file.", null); return }
        File(outputPath).delete()
        if (!File(tempOutputPath).renameTo(File(outputPath))) { File(tempOutputPath).delete(); promise.reject("storage", "Android could not publish the validated export output.", null); return }
        sendEvent("onExportProgress", mapOf("operationId" to operationId, "progress" to 1f))
        val durationUs = if (sourceEndUs != null && sourceEndUs > sourceStartUs) sourceEndUs - sourceStartUs else {
          val retriever = MediaMetadataRetriever(); try { retriever.setDataSource(context, Uri.parse(sourceUri)); (retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L) * 1000L } finally { retriever.release() }
        }
        promise.resolve(mapOf("outputUri" to File(outputPath).toURI().toString(), "durationUs" to durationUs, "width" to width, "height" to height, "frameRateCeiling" to frameRate))
      }
      override fun onError(composition: androidx.media3.transformer.Composition, result: ExportResult, exception: ExportException) {
        handler.removeCallbacks(progressPoller); activeExportTransformers.remove(operationId); val cancelled = cancelledExportOperations.remove(operationId)
        File(tempOutputPath).delete()
        promise.reject(if (cancelled) "cancelled" else "export_failed", if (cancelled) "Native production export was cancelled." else exception.message ?: "Android production export failed.", exception)
      }
    }).build()
    progressPoller = object : Runnable {
      override fun run() {
        val state = transformer.getProgress(progressHolder)
        if (state != Transformer.PROGRESS_STATE_NOT_STARTED) sendEvent("onExportProgress", mapOf("operationId" to operationId, "progress" to (progressHolder.progress / 100f)))
        if (state != Transformer.PROGRESS_STATE_NOT_STARTED && state != Transformer.PROGRESS_STATE_UNAVAILABLE) handler.postDelayed(this, 500L)
      }
    }
    activeExportTransformers[operationId] = transformer
    if (cancelledExportOperations.remove(operationId)) { activeExportTransformers.remove(operationId); promise.reject("cancelled", "Native production export was cancelled.", null); return }
    transformer.start(editedMediaItem, tempOutputPath); handler.post(progressPoller)
  }

  private fun requestedVideoBitrate(width: Int, height: Int, frameRate: Int, quality: String): Int {
    // Best-effort H.264 bitrate targets; device encoders may clamp these values.
    val bitsPerPixelFrame = when (quality) {
      "balanced" -> 0.075
      "maximum" -> 0.15
      else -> 0.11
    }
    return (width.toLong() * height.toLong() * frameRate.toLong() * bitsPerPixelFrame)
      .toLong()
      .coerceIn(1_500_000L, 50_000_000L)
      .toInt()
  }


  /**
   * Phase 1 media probe (Android). Reports only what MediaExtractor /
   * MediaMetadataRetriever actually expose; undeterminable fields are
   * omitted (the TS normaliser maps them to null). Colour values follow the
   * MediaFormat KEY_COLOR_* constants.
   */
  private fun probeMedia(request: Map<String, Any?>, promise: Promise) {
    val uri = request["uri"] as? String
    if (uri.isNullOrBlank()) {
      promise.reject("unavailable", "Probe request is missing uri.", null)
      return
    }
    val context = appContext.reactContext
    if (context == null) {
      promise.reject("unavailable", "Android React context is unavailable.", null)
      return
    }
    val result = mutableMapOf<String, Any?>()
    val extractor = MediaExtractor()
    try {
      val parsed = Uri.parse(uri)
      when (parsed.scheme) {
        "content", "file", "android.resource" -> extractor.setDataSource(context, parsed, null)
        "local" -> exportPath(context, uri)?.let { extractor.setDataSource(it) }
        null -> extractor.setDataSource(uri)
        else -> extractor.setDataSource(context, parsed, null)
      }
      var durationUs = 0L
      for (index in 0 until extractor.trackCount) {
        val format = extractor.getTrackFormat(index)
        val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
        if (format.containsKey(MediaFormat.KEY_DURATION)) {
          durationUs = maxOf(durationUs, format.getLong(MediaFormat.KEY_DURATION))
        }
        when {
          mime.startsWith("video/") -> {
            if (format.containsKey(MediaFormat.KEY_WIDTH)) result["width"] = format.getInteger(MediaFormat.KEY_WIDTH)
            if (format.containsKey(MediaFormat.KEY_HEIGHT)) result["height"] = format.getInteger(MediaFormat.KEY_HEIGHT)
            if (format.containsKey(MediaFormat.KEY_FRAME_RATE)) {
              val fps = try { format.getInteger(MediaFormat.KEY_FRAME_RATE) } catch (error: ClassCastException) { format.getFloat(MediaFormat.KEY_FRAME_RATE).toInt() }
              if (fps > 0) result["frameRate"] = mapOf("num" to fps, "den" to 1)
            }
            if (result["codec"] == null) result["codec"] = mime
            if (format.containsKey(MediaFormat.KEY_COLOR_STANDARD)) {
              result["colorPrimaries"] = when (format.getInteger(MediaFormat.KEY_COLOR_STANDARD)) {
                MediaFormat.COLOR_STANDARD_BT2020 -> "BT.2020"
                MediaFormat.COLOR_STANDARD_BT709 -> "BT.709"
                MediaFormat.COLOR_STANDARD_BT601_PAL -> "BT.601 PAL"
                MediaFormat.COLOR_STANDARD_BT601_NTSC -> "BT.601 NTSC"
                else -> null
              }
            }
            if (format.containsKey(MediaFormat.KEY_COLOR_TRANSFER)) {
              when (format.getInteger(MediaFormat.KEY_COLOR_TRANSFER)) {
                MediaFormat.COLOR_TRANSFER_ST2084 -> { result["colorTransfer"] = "SMPTE ST 2084 (PQ)"; result["hdrFormat"] = "pq" }
                MediaFormat.COLOR_TRANSFER_HLG -> { result["colorTransfer"] = "HLG"; result["hdrFormat"] = "hlg" }
                MediaFormat.COLOR_TRANSFER_SDR_VIDEO -> result["colorTransfer"] = "SDR video"
                MediaFormat.COLOR_TRANSFER_LINEAR -> result["colorTransfer"] = "Linear"
              }
            }
            if (format.containsKey(MediaFormat.KEY_COLOR_RANGE)) {
              result["colorMatrix"] = if (format.getInteger(MediaFormat.KEY_COLOR_RANGE) == MediaFormat.COLOR_RANGE_LIMITED) "limited" else "full"
            }
          }
          mime.startsWith("audio/") -> {
            if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) result["audioChannels"] = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) result["audioSampleRate"] = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
          }
        }
      }
      if (durationUs > 0) result["durationUs"] = durationUs
      val retriever = MediaMetadataRetriever()
      try {
        if (parsed.scheme.isNullOrBlank()) retriever.setDataSource(uri) else retriever.setDataSource(context, parsed)
        retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull()?.let { result["rotation"] = it }
        if (result["durationUs"] == null) {
          retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()?.let { if (it > 0) result["durationUs"] = it * 1000L }
        }
      } catch (error: Throwable) {
        // Rotation/duration metadata is best-effort; extractor data stands.
      } finally {
        retriever.release()
      }
      result.values.removeAll { it == null }
      promise.resolve(result)
    } catch (error: Throwable) {
      val aviraError = error as? AVIRAMediaError
      promise.reject(aviraError?.aviraCode ?: "unavailable", error.message, error)
    } finally {
      extractor.release()
    }
  }

  private fun cancelExport(operationId: String) { cancelledExportOperations.add(operationId); activeExportTransformers[operationId]?.cancel() }

  private fun exportPath(context: android.content.Context, value: String): String? {
    val uri = Uri.parse(value)
    val path = when (uri.scheme) {
      null -> value
      "file" -> uri.path
      // Phase 0: local:// media resolves to durable internal app storage
      // (filesDir), never the purgeable cache directory.
      "local" -> File(context.filesDir, "${uri.host ?: "avira"}/${uri.path.orEmpty().trimStart('/')}" ).path
      else -> null
    } ?: return null
    val file = File(path)
    file.parentFile?.mkdirs()
    return file.path
  }
}
