package com.avira.mediacore

import android.os.Handler
import android.os.Looper
import java.util.concurrent.ConcurrentHashMap
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Effects
import androidx.media3.transformer.Presentation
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
  private val activeTransformers = ConcurrentHashMap<String, Transformer>()
  private val cancelledOperations = ConcurrentHashMap.newKeySet<String>()

  override fun definition() = ModuleDefinition {
    Name("AVIRAMediaCore")
    Events("onProxyProgress")
    Function("getCapabilities") { getCapabilities() }
    AsyncFunction("renderPreview") { _: Map<String, Any?> ->
      throw AVIRAMediaError("preview_failed", true, "Native preview adapter is not compiled yet.")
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
    AsyncFunction("exportProject") { _: Map<String, Any?> ->
      throw AVIRAMediaError("export_failed", true, "Native production export adapter is not compiled yet.")
    }
  }

  class AVIRAMediaError(
    val aviraCode: String,
    val recoverable: Boolean,
    override val message: String,
  ) : IllegalStateException(message)

  fun getCapabilities(): Map<String, Boolean> = mapOf(
    "decoding" to false,
    "proxyGeneration" to true,
    "compositing" to false,
    "audioMixing" to false,
    "productionExport" to false,
  )

  fun renderPreview(request: Map<String, Any?>): Result<Map<String, Any?>> = Result.failure(
    AVIRAMediaError("preview_failed", true, "Native preview adapter is not compiled yet.")
  )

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
    if (kind != "video" && kind != "audio") {
      completion(Result.failure(AVIRAMediaError("unavailable", true, "Android Media3 proxy support currently handles video and audio.")))
      return
    }

    val maxHeight = (request["maxHeight"] as? Number)?.toInt()
    val mediaItem = MediaItem.fromUri(inputUri)
    val videoEffects = if (kind == "video" && maxHeight != null && maxHeight > 0) {
      listOf(Presentation.createForHeight(maxHeight))
    } else {
      emptyList()
    }
    val editedMediaItem = EditedMediaItem.Builder(mediaItem)
      .setEffects(Effects(emptyList(), videoEffects))
      .build()

    val handler = Handler(Looper.getMainLooper())
    val progressHolder = ProgressHolder()
    val context = appContext.reactContext
      ?: throw AVIRAMediaError("unavailable", true, "Android React context is unavailable.")
    val transformer = Transformer.Builder(context)
      .setAudioMimeType(MimeTypes.AUDIO_AAC)
      .setVideoMimeType(MimeTypes.VIDEO_H264)
      .addListener(object : Transformer.Listener {
      override fun onCompleted(composition: androidx.media3.transformer.Composition, result: ExportResult) {
          handler.removeCallbacksAndMessages(null)
          activeTransformers.remove(operationId)
          if (cancelledOperations.remove(operationId)) {
            completion(Result.failure(AVIRAMediaError("cancelled", true, "Native proxy preparation was cancelled.")))
          } else {
            onProgress(1f)
            sendEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to 1f))
            completion(Result.success(mapOf("proxyUri" to outputUri)))
          }
        }

        override fun onError(
          composition: androidx.media3.transformer.Composition,
          result: ExportResult,
          exception: ExportException,
        ) {
          handler.removeCallbacksAndMessages(null)
          activeTransformers.remove(operationId)
          val cancelled = cancelledOperations.remove(operationId)
          completion(Result.failure(AVIRAMediaError(if (cancelled) "cancelled" else "proxy_failed", true, if (cancelled) "Native proxy preparation was cancelled." else exception.message ?: "Android proxy export failed.")))
        }
      })
      .build()

    fun pollProgress() {
      val state = transformer.getProgress(progressHolder)
      if (state != Transformer.PROGRESS_STATE_NOT_STARTED) {
        val progress = progressHolder.progress / 100f
        onProgress(progress)
        sendEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to progress))
      }
      if (state != Transformer.PROGRESS_STATE_NOT_STARTED && state != Transformer.PROGRESS_STATE_UNAVAILABLE) {
        handler.postDelayed(::pollProgress, 500L)
      }
    }

    activeTransformers[operationId] = transformer
    if (cancelledOperations.remove(operationId)) {
      activeTransformers.remove(operationId)
      completion(Result.failure(AVIRAMediaError("cancelled", true, "Native proxy preparation was cancelled.")))
      return
    }
    transformer.start(editedMediaItem, outputUri)
    handler.post(::pollProgress)
  }

  private fun cancelProxy(operationId: String) {
    cancelledOperations.add(operationId)
    activeTransformers[operationId]?.cancel()
  }

  fun exportProject(request: Map<String, Any?>): Result<Map<String, Any?>> = Result.failure(
    AVIRAMediaError("export_failed", true, "Native production export adapter is not compiled yet.")
  )
}
