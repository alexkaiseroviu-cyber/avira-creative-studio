package com.avira.mediacore

import android.content.ContentValues
import android.content.Intent
import android.app.Activity
import android.app.AlertDialog
import android.os.Environment
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import android.util.Base64
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import java.io.File
import java.io.FileOutputStream
import java.io.FileInputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.roundToInt
import kotlin.math.sin
import androidx.annotation.OptIn
import androidx.core.content.FileProvider
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.VideoEncoderSettings
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Effects
import androidx.media3.effect.Presentation
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.BaseActivityEventListener
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReadableMap
import com.facebook.react.bridge.WritableMap
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.modules.core.DeviceEventManagerModule
import com.facebook.react.bridge.ReactMethod
import com.facebook.react.bridge.ReactContextBaseJavaModule

/**
 * Android native media adapter. Media3 Transformer is used for local proxy
 * preparation once the Android build includes the matching Media3 dependency.
 */
@OptIn(UnstableApi::class)
class AVIRAMediaCoreModule(private val reactContext: ReactApplicationContext) : ReactContextBaseJavaModule(reactContext) {
  // Phase 0: proxy and export operations use separate registries and
  // cancellation sets, so cancelling an operation in one domain can never
  // cancel an operation that happens to share its identifier in the other.
  private val activeProxyTransformers = ConcurrentHashMap<String, Transformer>()
  private val activeExportTransformers = ConcurrentHashMap<String, Transformer>()
  private val cancelledProxyOperations = ConcurrentHashMap.newKeySet<String>()
  private val cancelledExportOperations = ConcurrentHashMap.newKeySet<String>()
  // Keep interface feedback single-voice: rapid taps replace, rather than
  // stack, the previous short confirmation sound.
  private var feedbackTrack: AudioTrack? = null
  private var pendingPickerPromise: Promise? = null
  private val mediaPickerRequestCode = 7418
  private val captureRequestCode = 7419
  private var pendingCapturePromise: Promise? = null
  private var pendingCaptureKind: String? = null
  private var pendingCaptureOutputUri: Uri? = null
  private var pendingCapturePhotoFile: File? = null

  init {
    reactContext.addActivityEventListener(object : BaseActivityEventListener() {
      override fun onActivityResult(activity: Activity, requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == mediaPickerRequestCode) handleMediaPickerResult(resultCode, data)
        else if (requestCode == captureRequestCode) handleCaptureResult(resultCode, data)
      }
    })
  }

  override fun getName() = "AVIRAMediaCore"

  // Session credentials are encrypted with an AES-256-GCM key protected by Android Keystore.
  private val secureStorageAlias = "avira_secure_storage_v1"
  private val secureStoragePreferences by lazy {
    reactContext.getSharedPreferences("avira_secure_storage", android.content.Context.MODE_PRIVATE)
  }

  private fun secureStorageKey(): SecretKey {
    val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    (keyStore.getKey(secureStorageAlias, null) as? SecretKey)?.let { return it }
    val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
    generator.init(
      KeyGenParameterSpec.Builder(
        secureStorageAlias,
        KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
      )
        .setKeySize(256)
        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
        .setRandomizedEncryptionRequired(true)
        .build()
    )
    return generator.generateKey()
  }

  @ReactMethod
  fun getSecureValue(key: String, promise: Promise) {
    try {
      val stored = secureStoragePreferences.getString(key, null)
      if (stored == null) {
        promise.resolve(null)
        return
      }
      val payload = Base64.decode(stored, Base64.NO_WRAP)
      if (payload.size <= 12) throw IllegalStateException("Stored secure value is malformed.")
      val iv = payload.copyOfRange(0, 12)
      val ciphertext = payload.copyOfRange(12, payload.size)
      val cipher = Cipher.getInstance("AES/GCM/NoPadding")
      cipher.init(Cipher.DECRYPT_MODE, secureStorageKey(), GCMParameterSpec(128, iv))
      promise.resolve(String(cipher.doFinal(ciphertext), Charsets.UTF_8))
    } catch (error: Throwable) {
      promise.reject("secure_storage_read", "Android could not read the encrypted secure value.", error)
    }
  }

  @ReactMethod
  fun setSecureValue(key: String, value: String, promise: Promise) {
    try {
      require(key.isNotBlank()) { "Secure storage key cannot be empty." }
      val cipher = Cipher.getInstance("AES/GCM/NoPadding")
      cipher.init(Cipher.ENCRYPT_MODE, secureStorageKey())
      val iv = cipher.iv
      val ciphertext = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
      val payload = iv + ciphertext
      val saved = secureStoragePreferences.edit()
        .putString(key, Base64.encodeToString(payload, Base64.NO_WRAP))
        .commit()
      if (!saved) throw IllegalStateException("Encrypted secure value could not be persisted.")
      promise.resolve(true)
    } catch (error: Throwable) {
      promise.reject("secure_storage_write", "Android could not store the encrypted secure value.", error)
    }
  }

  @ReactMethod
  fun deleteSecureValue(key: String, promise: Promise) {
    try {
      val deleted = secureStoragePreferences.edit().remove(key).commit()
      if (!deleted && secureStoragePreferences.contains(key)) {
        throw IllegalStateException("Secure value could not be deleted.")
      }
      promise.resolve(true)
    } catch (error: Throwable) {
      promise.reject("secure_storage_delete", "Android could not delete the secure value.", error)
    }
  }


  @ReactMethod
  fun captureMedia(promise: Promise) {
    val activity = reactContext.currentActivity
    if (activity == null) {
      promise.reject("camera_unavailable", "Camera capture requires an active Android screen.")
      return
    }
    if (pendingCapturePromise != null || pendingPickerPromise != null) {
      promise.reject("picker_busy", "Another media selection is already open.")
      return
    }
    Handler(Looper.getMainLooper()).post {
      AlertDialog.Builder(activity)
        .setTitle("Capture media")
        .setItems(arrayOf("Photo", "Video")) { _, which ->
          launchCaptureIntent(activity, if (which == 0) "photo" else "video", promise)
        }
        .setNegativeButton("Cancel") { _, _ -> promise.resolve(Arguments.createArray()) }
        .setOnCancelListener { promise.resolve(Arguments.createArray()) }
        .show()
    }
  }

  private fun launchCaptureIntent(activity: Activity, kind: String, promise: Promise) {
    try {
      val intent: Intent
      if (kind == "photo") {
        val cameraDirectory = File(activity.getExternalFilesDir(Environment.DIRECTORY_PICTURES), "AVIRA")
        if (!cameraDirectory.exists() && !cameraDirectory.mkdirs()) throw IllegalStateException("Android could not prepare the camera output directory.")
        val outputFile = File(cameraDirectory, "AVIRA-camera-${System.currentTimeMillis()}.jpg")
        val outputUri = FileProvider.getUriForFile(activity, "${activity.packageName}.fileprovider", outputFile)
        pendingCaptureOutputUri = outputUri
        pendingCapturePhotoFile = outputFile
        intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
          putExtra(MediaStore.EXTRA_OUTPUT, outputUri)
          addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
      } else {
        intent = Intent(MediaStore.ACTION_VIDEO_CAPTURE).apply {
          putExtra(MediaStore.EXTRA_VIDEO_QUALITY, 1)
        }
      }
      if (intent.resolveActivity(activity.packageManager) == null) {
        pendingCapturePhotoFile?.delete()
        pendingCaptureOutputUri?.let { if (it.scheme == "content") reactContext.contentResolver.delete(it, null, null) }
        pendingCaptureOutputUri = null
        pendingCapturePhotoFile = null
        throw IllegalStateException("No compatible camera application is available.")
      }
      pendingCaptureKind = kind
      pendingCapturePromise = promise
      activity.startActivityForResult(intent, captureRequestCode)
    } catch (error: Throwable) {
      pendingCapturePromise = null
      pendingCaptureKind = null
      pendingCapturePhotoFile?.delete()
      pendingCaptureOutputUri?.let { if (it.scheme == "content") reactContext.contentResolver.delete(it, null, null) }
      pendingCaptureOutputUri = null
      pendingCapturePhotoFile = null
      promise.reject("camera_unavailable", error.message ?: "Android could not start camera capture.", error)
    }
  }

  private fun handleCaptureResult(resultCode: Int, data: Intent?) {
    val promise = pendingCapturePromise ?: return
    val kind = pendingCaptureKind ?: "photo"
    val sourceUri = pendingCaptureOutputUri ?: data?.data
    pendingCapturePromise = null
    pendingCaptureKind = null
    pendingCaptureOutputUri = null
    val photoFile = pendingCapturePhotoFile
    pendingCapturePhotoFile = null
    if (resultCode != Activity.RESULT_OK || sourceUri == null) {
      photoFile?.delete()
      sourceUri?.let { if (it.scheme == "content" && photoFile == null) reactContext.contentResolver.delete(it, null, null) }
      promise.resolve(Arguments.createArray())
      return
    }
    try {
      val mimeType = reactContext.contentResolver.getType(sourceUri) ?: if (kind == "photo") "image/jpeg" else "video/mp4"
      val extension = MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType) ?: if (kind == "photo") "jpg" else "mp4"
      val directory = File(reactContext.filesDir, "avira-media/imports")
      if (!directory.exists() && !directory.mkdirs()) throw IllegalStateException("Could not create AVIRA camera import directory.")
      val destination = File(directory, "${UUID.randomUUID()}.${extension}")
      val sourceStream = if (photoFile != null) photoFile.inputStream() else reactContext.contentResolver.openInputStream(sourceUri)
      sourceStream?.use { input -> FileOutputStream(destination).use { output -> input.copyTo(output) } }
        ?: throw IllegalStateException("Android could not read the captured media.")
      photoFile?.delete()
      if (photoFile == null && sourceUri.scheme == "content") reactContext.contentResolver.delete(sourceUri, null, null)
      val item = Arguments.createMap().apply {
        putString("uri", destination.toURI().toString())
        putString("name", if (kind == "photo") "Camera photo.$extension" else "Camera video.$extension")
        putString("mimeType", mimeType)
        putString("kind", kind)
        putDouble("sizeBytes", destination.length().toDouble())
      }
      promise.resolve(Arguments.createArray().apply { pushMap(item) })
    } catch (error: Throwable) {
      photoFile?.delete()
      if (photoFile == null && sourceUri.scheme == "content") reactContext.contentResolver.delete(sourceUri, null, null)
      promise.reject("camera_import_failed", error.message ?: "Android could not import the captured media.", error)
    }
  }

  @ReactMethod
  fun pickMedia(kind: String, multiple: Boolean, promise: Promise) {
    if (pendingPickerPromise != null) {
      promise.reject("picker_busy", "Another media selection is already open.")
      return
    }
    val activity = reactContext.currentActivity
    if (activity == null) {
      promise.reject("picker_unavailable", "The media picker requires an active Android screen.")
      return
    }
    val mimeTypes = when (kind) {
      "photo" -> arrayOf("image/*")
      "video" -> arrayOf("video/*")
      "audio" -> arrayOf("audio/*")
      else -> arrayOf("image/*", "video/*", "audio/*")
    }
    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
      addCategory(Intent.CATEGORY_OPENABLE)
      type = "*/*"
      putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes)
      putExtra(Intent.EXTRA_ALLOW_MULTIPLE, multiple)
    }
    pendingPickerPromise = promise
    try {
      activity.startActivityForResult(intent, mediaPickerRequestCode)
    } catch (error: Throwable) {
      pendingPickerPromise = null
      promise.reject("picker_unavailable", error.message ?: "Android could not open the media picker.", error)
    }
  }

  private fun handleMediaPickerResult(resultCode: Int, data: Intent?) {
    val promise = pendingPickerPromise ?: return
    pendingPickerPromise = null
    if (resultCode != Activity.RESULT_OK || data == null) {
      promise.resolve(Arguments.createArray())
      return
    }
    val selectedUris = mutableListOf<Uri>()
    data.clipData?.let { clip ->
      for (index in 0 until clip.itemCount) selectedUris.add(clip.getItemAt(index).uri)
    }
    if (selectedUris.isEmpty()) data.data?.let(selectedUris::add)
    val results = Arguments.createArray()
    try {
      selectedUris.distinct().forEach { sourceUri ->
        val resolver = reactContext.contentResolver
        val mimeType = resolver.getType(sourceUri) ?: "application/octet-stream"
        val mediaKind = when {
          mimeType.startsWith("image/") -> "photo"
          mimeType.startsWith("video/") -> "video"
          mimeType.startsWith("audio/") -> "audio"
          else -> return@forEach
        }
        val displayName = resolver.query(sourceUri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
          if (cursor.moveToFirst()) cursor.getString(0) else null
        } ?: "Imported media"
        val extension = MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType)
          ?: displayName.substringAfterLast('.', "").takeIf { it.length in 2..5 }
          ?: when (mediaKind) { "photo" -> "jpg"; "video" -> "mp4"; else -> "m4a" }
        val directory = File(reactContext.filesDir, "avira-media/imports")
        if (!directory.exists() && !directory.mkdirs()) throw IllegalStateException("AVIRA could not create its media import directory.")
        val destination = File(directory, "${UUID.randomUUID()}.${extension.lowercase()}")
        resolver.openInputStream(sourceUri)?.use { input ->
          FileOutputStream(destination).use { output -> input.copyTo(output) }
        } ?: throw IllegalStateException("Android could not read the selected media file.")
        val item = Arguments.createMap().apply {
          putString("uri", destination.toURI().toString())
          putString("name", displayName)
          putString("mimeType", mimeType)
          putString("kind", mediaKind)
          putDouble("sizeBytes", destination.length().toDouble())
        }
        results.pushMap(item)
      }
      promise.resolve(results)
    } catch (error: Throwable) {
      promise.reject("media_import_failed", error.message ?: "Android could not import the selected media.", error)
    }
  }

  @ReactMethod
  fun ensureMediaDirectories(promise: Promise) {
    try {
      val root = File(reactContext.filesDir, "avira-media")
      listOf("imports", "waveforms", "exports", "batch", "proxies", "photos", "wallpapers").forEach { name ->
        val directory = File(root, name)
        if (!directory.exists() && !directory.mkdirs()) throw IllegalStateException("Could not create AVIRA media directory: $name")
      }
      promise.resolve(true)
    } catch (error: Throwable) {
      promise.reject("storage", error.message ?: "Android could not prepare AVIRA media storage.", error)
    }
  }

  @ReactMethod
  fun inspectMediaFile(request: ReadableMap, promise: Promise) {
    val uri = request.getString("uri")
    val path = uri?.let { exportPath(reactContext, it) }
    val file = path?.let(::File)
    promise.resolve(Arguments.createMap().apply {
      putBoolean("exists", file?.isFile == true && (file?.length() ?: 0L) > 0L)
      putDouble("sizeBytes", if (file?.isFile == true) file.length().toDouble() else 0.0)
    })
  }

  @ReactMethod
  fun deleteMediaFile(request: ReadableMap, promise: Promise) {
    val uri = request.getString("uri")
    val path = uri?.let { exportPath(reactContext, it) }
    val file = path?.let(::File)
    promise.resolve(Arguments.createMap().apply { putBoolean("deleted", file?.let { !it.exists() || it.delete() } ?: false) })
  }

  @ReactMethod
  fun copyMediaFile(request: ReadableMap, promise: Promise) {
    try {
      val sourceUri = request.getString("sourceUri") ?: throw IllegalArgumentException("Missing sourceUri.")
      val assetId = request.getString("assetId") ?: UUID.randomUUID().toString()
      val kind = request.getString("kind") ?: "video"
      val sourcePath = exportPath(reactContext, sourceUri) ?: throw IllegalArgumentException("Unsupported media source URI.")
      val source = File(sourcePath)
      if (!source.isFile) throw IllegalStateException("The selected source media file does not exist.")
      val directory = File(reactContext.filesDir, "avira-media/imports")
      if (!directory.exists() && !directory.mkdirs()) throw IllegalStateException("Could not create AVIRA imports directory.")
      val extension = source.extension.ifBlank { when (kind) { "photo" -> "jpg"; "audio" -> "m4a"; else -> "mp4" } }
      val destination = File(directory, "$assetId.$extension")
      if (destination.exists() && !destination.delete()) throw IllegalStateException("Could not replace the existing AVIRA media copy.")
      source.inputStream().use { input -> destination.outputStream().use { output -> input.copyTo(output) } }
      if (!destination.isFile || destination.length() <= 0L) throw IllegalStateException("The copied media file is empty.")
      promise.resolve(Arguments.createMap().apply {
        putString("uri", destination.toURI().toString())
        putDouble("sizeBytes", destination.length().toDouble())
        putBoolean("durable", true)
      })
    } catch (error: Throwable) {
      promise.reject("storage", error.message ?: "Android could not copy the selected media.", error)
    }
  }

  @ReactMethod
  fun writeTextFile(request: ReadableMap, promise: Promise) {
    try {
      val uri = request.getString("uri") ?: throw IllegalArgumentException("Missing destination URI.")
      val contents = request.getString("contents") ?: ""
      val path = exportPath(reactContext, uri) ?: throw IllegalArgumentException("Unsupported destination URI.")
      val file = File(path)
      file.parentFile?.mkdirs()
      file.writeText(contents, Charsets.UTF_8)
      promise.resolve(Arguments.createMap().apply {
        putString("uri", file.toURI().toString())
        putDouble("sizeBytes", file.length().toDouble())
      })
    } catch (error: Throwable) {
      promise.reject("storage", error.message ?: "Android could not write the AVIRA file.", error)
    }
  }

  @ReactMethod(isBlockingSynchronousMethod = true)
  fun getCapabilities(): WritableMap = Arguments.createMap().apply {
    getCapabilitiesInternal().forEach { (key, value) -> putBoolean(key, value) }
  }

  @ReactMethod fun playFeedbackSound(kind: String, volume: Double) {
    Handler(Looper.getMainLooper()).post {
      var track: AudioTrack? = null
      try {
        val cues = when (kind) {
          "select" -> listOf(2200.0 to 0.024)
          "commit" -> listOf(880.0 to 0.038, 1320.0 to 0.052)
          "success" -> listOf(880.0 to 0.038, 1175.0 to 0.048, 1568.0 to 0.066)
          "warning" -> listOf(740.0 to 0.075, 587.0 to 0.085)
          "error" -> listOf(440.0 to 0.085, 330.0 to 0.105)
          else -> listOf(1760.0 to 0.028)
        }
        val sampleRate = 48_000
        val frameCount = (cues.sumOf { it.second } * sampleRate).toInt()
        if (frameCount <= 0) return@post
        val samples = ShortArray(frameCount)
        var cursor = 0
        val gain = volume.coerceIn(0.0, 1.0) * 0.16
        cues.forEach { (frequency, duration) ->
          val count = (duration * sampleRate).toInt()
          for (index in 0 until count) {
            if (cursor >= samples.size) break
            val attack = (index / (sampleRate * 0.004)).coerceAtMost(1.0)
            val release = ((count - index) / (sampleRate * 0.012)).coerceAtMost(1.0)
            val envelope = minOf(attack, release)
            val wave = sin(2.0 * Math.PI * frequency * index / sampleRate)
            samples[cursor++] = (wave * gain * envelope * Short.MAX_VALUE).toInt().toShort()
          }
        }
        feedbackTrack?.let { previous ->
          try { previous.pause(); previous.flush(); previous.stop() } catch (_: Throwable) { }
          try { previous.release() } catch (_: Throwable) { }
        }
        val createdTrack = AudioTrack(
          AudioManager.STREAM_SYSTEM,
          sampleRate,
          AudioFormat.CHANNEL_OUT_MONO,
          AudioFormat.ENCODING_PCM_16BIT,
          samples.size * 2,
          AudioTrack.MODE_STATIC
        )
        track = createdTrack
        if (createdTrack.state != AudioTrack.STATE_INITIALIZED) {
          createdTrack.release()
          return@post
        }
        feedbackTrack = createdTrack
        createdTrack.write(samples, 0, samples.size)
        createdTrack.play()
        val activeTrack = createdTrack
        Handler(Looper.getMainLooper()).postDelayed({
          if (feedbackTrack === activeTrack) {
            feedbackTrack = null
            try { activeTrack.stop() } catch (_: Throwable) { }
            activeTrack.release()
          }
        }, (frameCount * 1000L / sampleRate) + 100L)
      } catch (_: Throwable) {
        if (feedbackTrack === track) feedbackTrack = null
        try { track?.release() } catch (_: Throwable) { }
        // Interface feedback is best-effort and must not interrupt editing.
      }
    }
  }

  @ReactMethod fun playFeedbackHaptic(kind: String) {
    val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      reactContext.getSystemService(VibratorManager::class.java)?.defaultVibrator
    } else {
      @Suppress("DEPRECATION")
      reactContext.getSystemService(android.content.Context.VIBRATOR_SERVICE) as? Vibrator
    } ?: return
    if (!vibrator.hasVibrator()) return
    // A new deliberate interaction supersedes any still-running pattern.
    vibrator.cancel()
    val (timings, amplitudes) = when (kind) {
      "select" -> longArrayOf(0, 8) to intArrayOf(0, 42)
      "commit" -> longArrayOf(0, 22) to intArrayOf(0, 105)
      "success" -> longArrayOf(0, 16, 55, 24) to intArrayOf(0, 78, 0, 112)
      "warning" -> longArrayOf(0, 28, 65, 28) to intArrayOf(0, 105, 0, 105)
      "error" -> longArrayOf(0, 35, 45, 35) to intArrayOf(0, 125, 0, 125)
      else -> longArrayOf(0, 12) to intArrayOf(0, 58)
    }
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        vibrator.vibrate(VibrationEffect.createWaveform(timings, amplitudes, -1))
      } else {
        @Suppress("DEPRECATION")
        vibrator.vibrate(timings, -1)
      }
    } catch (_: SecurityException) {
      // Haptics are best-effort and must not interrupt the user's action.
    }
  }

  @ReactMethod fun renderPreview(request: ReadableMap, promise: Promise) = renderPreviewInternal(request.toHashMap(), promise)
  @ReactMethod fun prepareProxy(request: ReadableMap, promise: Promise) {
    val values = request.toHashMap()
    prepareProxyInternal(values, onProgress = { progress ->
      val operationId = values["operationId"] as? String
      if (operationId != null) emitEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to progress))
    }, completion = { result ->
      result.onSuccess { promise.resolve(it) }.onFailure { error ->
        val aviraError = error as? AVIRAMediaError
        promise.reject(aviraError?.aviraCode ?: "proxy_failed", error.message, error)
      }
    })
  }
  @ReactMethod fun cancelProxy(operationId: String) = cancelProxyInternal(operationId)
  @ReactMethod fun exportProject(request: ReadableMap, promise: Promise) = exportProjectInternal(request.toHashMap(), promise)
  @ReactMethod fun cancelExport(operationId: String) = cancelExportInternal(operationId)
  @ReactMethod fun exportComposition(request: ReadableMap, promise: Promise) = exportCompositionInternal(request.toHashMap(), promise)
  @ReactMethod fun renderPhoto(request: ReadableMap, promise: Promise) = renderPhotoInternal(request.toHashMap(), promise)
  @ReactMethod fun saveToPhotoLibrary(request: ReadableMap, promise: Promise) = saveToPhotoLibraryInternal(request.toHashMap(), promise)
  @ReactMethod fun probeMedia(request: ReadableMap, promise: Promise) = probeMediaInternal(request.toHashMap(), promise)
  @ReactMethod fun extractWaveformPeaks(request: ReadableMap, promise: Promise) {
    promise.resolve(mapOf("supported" to false, "reason" to "Waveform peak extraction is not implemented on Android in this build."))
  }
  @ReactMethod fun buildComposition(request: ReadableMap, promise: Promise) {
    promise.resolve(mapOf("supported" to false, "durationUs" to 0L, "videoTrackCount" to 0, "audioTrackCount" to 0, "reason" to "Android composition preview building is not shipped in this build."))
  }
  @ReactMethod fun addListener(eventName: String) {}
  @ReactMethod fun removeListeners(count: Int) {}
  private fun emitEvent(eventName: String, payload: Map<String, Any?>) {
    reactApplicationContext.getJSModule(DeviceEventManagerModule.RCTDeviceEventEmitter::class.java)
      .emit(eventName, Arguments.makeNativeMap(payload))
  }

  class AVIRAMediaError(
    val aviraCode: String,
    val recoverable: Boolean,
    override val message: String,
  ) : IllegalStateException(message)

  private fun getCapabilitiesInternal(): Map<String, Boolean> = mapOf(
    "decoding" to true,
    "proxyGeneration" to true,
    // Compositing stays false: Android ships no composition player and
    // no layered export in this build. Audio mixing is true because
    // composition export mixes one EditedMediaItemSequence per audio
    // track into a single output; per-clip gain automation remains
    // gated off in the TS support matrix (no native gain effect here).
    "compositing" to false,
    "audioMixing" to true,
    "productionExport" to true,
  )

  private fun renderPreviewInternal(request: Map<String, Any?>, promise: Promise) {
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
      val context = reactApplicationContext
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

  private fun prepareProxyInternal(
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
    val context = reactApplicationContext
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
            emitEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to 1f))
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
          emitEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to progress))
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
        emitEvent("onProxyProgress", mapOf("operationId" to operationId, "progress" to 1f))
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

  private fun cancelProxyInternal(operationId: String) {
    cancelledProxyOperations.add(operationId)
    activeProxyTransformers[operationId]?.cancel()
  }

  private fun exportProjectInternal(request: Map<String, Any?>, promise: Promise) {
    val sourceUri = request["sourceUri"] as? String
    val outputUri = request["outputUri"] as? String
    val operationId = request["operationId"] as? String
    if (sourceUri.isNullOrBlank() || outputUri.isNullOrBlank() || operationId.isNullOrBlank()) {
      promise.reject("export_failed", "Export request is missing sourceUri, outputUri, or operationId.", null); return
    }
    if ((request["format"] as? String ?: "mp4") != "mp4") {
      promise.reject("export_failed", "Android production export currently supports MP4 output only.", null); return
    }
    val context = reactApplicationContext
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
        emitEvent("onExportProgress", mapOf("operationId" to operationId, "progress" to 1f))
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
        if (state != Transformer.PROGRESS_STATE_NOT_STARTED) emitEvent("onExportProgress", mapOf("operationId" to operationId, "progress" to (progressHolder.progress / 100f)))
        if (state != Transformer.PROGRESS_STATE_NOT_STARTED && state != Transformer.PROGRESS_STATE_UNAVAILABLE) handler.postDelayed(this, 500L)
      }
    }
    activeExportTransformers[operationId] = transformer
    if (cancelledExportOperations.remove(operationId)) { activeExportTransformers.remove(operationId); promise.reject("cancelled", "Native production export was cancelled.", null); return }
    transformer.start(editedMediaItem, tempOutputPath); handler.post(progressPoller)
  }

  /**
   * Composition export (Android): render the compiled spec as a Media3
   * Transformer Composition — one sequential EditedMediaItemSequence
   * for video (each item clipped to its source range and presented at
   * the canvas size) and one sequence per audio track. The TS support
   * matrix (features/media/export-support.ts) gates every feature this
   * path does not implement (layers, text, transitions, colour grade,
   * per-clip gain/transforms) before a request can reach here; the
   * gain check below is defence in depth, not a silent drop.
   */
  private fun exportCompositionInternal(request: Map<String, Any?>, promise: Promise) {
    val operationId = request["operationId"] as? String
    val outputUri = request["outputUri"] as? String
    @Suppress("UNCHECKED_CAST")
    val spec = request["spec"] as? Map<String, Any?>
    if (operationId.isNullOrBlank() || outputUri.isNullOrBlank() || spec == null) {
      promise.reject("export_failed", "Composition export request is missing spec, outputUri, or operationId.", null); return
    }
    if ((request["format"] as? String ?: "mp4") != "mp4") {
      promise.reject("export_failed", "Android composition export supports MP4 output only.", null); return
    }
    val context = reactApplicationContext
    if (context == null) { promise.reject("unavailable", "Android React context is unavailable.", null); return }
    val outputPath = exportPath(context, outputUri)
    if (outputPath == null) { promise.reject("export_failed", "Android composition export requires a local file destination.", null); return }
    val width = (request["width"] as? Number)?.toInt() ?: 0
    val height = (request["height"] as? Number)?.toInt() ?: 0
    val frameRate = (request["frameRate"] as? Number)?.toInt() ?: 0
    if (width <= 0 || height <= 0 || frameRate <= 0) {
      promise.reject("export_failed", "Composition export width, height, and frameRate must be positive.", null); return
    }
    val includeAudio = request["includeAudio"] as? Boolean ?: true
    val quality = request["quality"] as? String ?: "high"

    fun clipItem(clip: Map<String, Any?>, withVideoPresentation: Boolean): EditedMediaItem? {
      val uri = clip["uri"] as? String ?: return null
      val sourceInUs = (clip["sourceInUs"] as? Number)?.toLong() ?: return null
      val durationUs = (clip["durationUs"] as? Number)?.toLong() ?: return null
      if (durationUs <= 0L) return null
      val clipping = MediaItem.ClippingConfiguration.Builder()
        .setStartPositionUs(sourceInUs)
        .setEndPositionUs(sourceInUs + durationUs)
        .build()
      val mediaItem = MediaItem.Builder().setUri(uri).setClippingConfiguration(clipping).build()
      val builder = EditedMediaItem.Builder(mediaItem)
      if (withVideoPresentation) {
        builder.setFrameRate(frameRate)
        builder.setEffects(Effects(emptyList(), listOf(Presentation.createForWidthAndHeight(width, height, Presentation.LAYOUT_SCALE_TO_FIT))))
      }
      return builder.build()
    }

    @Suppress("UNCHECKED_CAST")
    val videoClips = (spec["videoClips"] as? List<*>)?.mapNotNull { it as? Map<String, Any?> } ?: emptyList()
    @Suppress("UNCHECKED_CAST")
    val audioClips = (spec["audioClips"] as? List<*>)?.mapNotNull { it as? Map<String, Any?> } ?: emptyList()
    if (videoClips.isEmpty() && audioClips.isEmpty()) {
      promise.reject("export_failed", "The composition is empty — it has no clips.", null); return
    }
    for (clip in audioClips) {
      val gain = (clip["gain"] as? Number)?.toDouble() ?: 1.0
      if (gain != 1.0) {
        promise.reject("export_failed", "Android composition export does not apply per-clip audio gain; the timeline must be gated before export.", null); return
      }
    }

    val sequences = mutableListOf<EditedMediaItemSequence>()
    if (videoClips.isNotEmpty()) {
      val items = videoClips.map { clip ->
        clipItem(clip, withVideoPresentation = true)
          ?: run { promise.reject("export_failed", "A video clip in the composition is missing its source range.", null); return }
      }
      sequences.add(EditedMediaItemSequence(items))
    }
    if (includeAudio && audioClips.isNotEmpty()) {
      val byTrack = LinkedHashMap<String, MutableList<EditedMediaItem>>()
      for (clip in audioClips) {
        val trackId = clip["trackId"] as? String ?: "audio"
        val item = clipItem(clip, withVideoPresentation = false)
          ?: run { promise.reject("export_failed", "An audio clip in the composition is missing its source range.", null); return }
        byTrack.getOrPut(trackId) { mutableListOf() }.add(item)
      }
      for ((_, items) in byTrack) {
        sequences.add(EditedMediaItemSequence(items))
      }
    }
    val composition = Composition.Builder(sequences).build()
    val durationUs = (spec["durationUs"] as? Number)?.toLong() ?: 0L

    val tempOutputPath = "$outputPath.avira-tmp"
    File(tempOutputPath).delete()
    val targetBitrate = requestedVideoBitrate(width, height, frameRate, quality)
    val encoderFactory = DefaultEncoderFactory.Builder(context)
      .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(targetBitrate).build())
      .build()
    val handler = Handler(Looper.getMainLooper()); val progressHolder = ProgressHolder()
    lateinit var progressPoller: Runnable
    val transformer = Transformer.Builder(context).setEncoderFactory(encoderFactory).setAudioMimeType(MimeTypes.AUDIO_AAC).setVideoMimeType(MimeTypes.VIDEO_H264).addListener(object : Transformer.Listener {
      override fun onCompleted(completedComposition: Composition, result: ExportResult) {
        handler.removeCallbacks(progressPoller); activeExportTransformers.remove(operationId)
        if (cancelledExportOperations.remove(operationId)) { File(tempOutputPath).delete(); promise.reject("cancelled", "Native composition export was cancelled.", null); return }
        if (File(tempOutputPath).length() <= 0L) { File(tempOutputPath).delete(); promise.reject("export_failed", "Android composition export produced an empty output file.", null); return }
        File(outputPath).delete()
        if (!File(tempOutputPath).renameTo(File(outputPath))) { File(tempOutputPath).delete(); promise.reject("storage", "Android could not publish the validated composition export output.", null); return }
        emitEvent("onExportProgress", mapOf("operationId" to operationId, "progress" to 1f))
        promise.resolve(mapOf("outputUri" to File(outputPath).toURI().toString(), "durationUs" to durationUs, "width" to width, "height" to height, "frameRateCeiling" to frameRate))
      }
      override fun onError(errorComposition: Composition, result: ExportResult, exception: ExportException) {
        handler.removeCallbacks(progressPoller); activeExportTransformers.remove(operationId); val cancelled = cancelledExportOperations.remove(operationId)
        File(tempOutputPath).delete()
        promise.reject(if (cancelled) "cancelled" else "export_failed", if (cancelled) "Native composition export was cancelled." else exception.message ?: "Android composition export failed.", exception)
      }
    }).build()
    progressPoller = object : Runnable {
      override fun run() {
        val state = transformer.getProgress(progressHolder)
        if (state != Transformer.PROGRESS_STATE_NOT_STARTED) emitEvent("onExportProgress", mapOf("operationId" to operationId, "progress" to (progressHolder.progress / 100f)))
        if (state != Transformer.PROGRESS_STATE_NOT_STARTED && state != Transformer.PROGRESS_STATE_UNAVAILABLE) handler.postDelayed(this, 500L)
      }
    }
    activeExportTransformers[operationId] = transformer
    if (cancelledExportOperations.remove(operationId)) { activeExportTransformers.remove(operationId); promise.reject("cancelled", "Native composition export was cancelled.", null); return }
    transformer.start(composition, tempOutputPath); handler.post(progressPoller)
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
  private fun probeMediaInternal(request: Map<String, Any?>, promise: Promise) {
    val uri = request["uri"] as? String
    if (uri.isNullOrBlank()) {
      promise.reject("unavailable", "Probe request is missing uri.", null)
      return
    }
    val context = reactApplicationContext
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

  private fun cancelExportInternal(operationId: String) { cancelledExportOperations.add(operationId); activeExportTransformers[operationId]?.cancel() }

  /**
   * Photo-editor render: bake rotation, center crop, and colour
   * adjustments (mapped by features/photo/render.ts into exposure EV,
   * brightness, contrast, saturation, temperature delta) into a
   * full-resolution JPEG in durable storage. Colour runs in two explicit
   * passes — saturation, then per-channel scale/offset for exposure,
   * contrast, brightness, warmth — so the matrix order is unambiguous.
   * Output is written to a temp sibling and renamed after validation,
   * matching the export pipeline's atomicity rule.
   */
  private fun renderPhotoInternal(request: Map<String, Any?>, promise: Promise) {
    val context = reactApplicationContext
    if (context == null) { promise.reject("unavailable", "Android React context is unavailable.", null); return }
    val sourceUri = request["sourceUri"] as? String
    val outputUri = request["outputUri"] as? String
    if (sourceUri.isNullOrBlank() || outputUri.isNullOrBlank()) {
      promise.reject("export_failed", "Photo render request is missing sourceUri or outputUri.", null); return
    }
    val outputPath = exportPath(context, outputUri)
    if (outputPath == null) { promise.reject("export_failed", "Photo render requires a local file destination.", null); return }
    val rotation = (request["rotationDeg"] as? Number)?.toFloat() ?: 0f
    val cropX = (request["cropX"] as? Number)?.toDouble() ?: 0.0
    val cropY = (request["cropY"] as? Number)?.toDouble() ?: 0.0
    val cropWidth = (request["cropWidth"] as? Number)?.toDouble() ?: 0.0
    val cropHeight = (request["cropHeight"] as? Number)?.toDouble() ?: 0.0
    val outputWidth = (request["outputWidth"] as? Number)?.toInt() ?: 0
    val outputHeight = (request["outputHeight"] as? Number)?.toInt() ?: 0
    if (cropWidth < 1 || cropHeight < 1 || outputWidth < 1 || outputHeight < 1) {
      promise.reject("export_failed", "Photo render request has invalid crop or output dimensions.", null); return
    }
    val params = request["params"] as? Map<*, *> ?: emptyMap<String, Any?>()
    fun param(name: String, fallback: Double): Double = (params[name] as? Number)?.toDouble() ?: fallback
    val exposureEv = param("exposureEv", 0.0)
    val brightness = param("brightness", 0.0)
    val contrast = param("contrast", 1.0)
    val saturation = param("saturation", 1.0)
    val temperatureDeltaK = param("temperatureDeltaK", 0.0)

    Thread {
      val owned = mutableListOf<Bitmap>()
      try {
        val uri = Uri.parse(sourceUri)
        fun openSource() = when (uri.scheme) {
          "local" -> exportPath(context, sourceUri)?.let { FileInputStream(File(it)) }
          "content" -> context.contentResolver.openInputStream(uri)
          "file" -> uri.path?.let { FileInputStream(File(it)) }
          null -> FileInputStream(File(sourceUri))
          else -> context.contentResolver.openInputStream(uri)
        } ?: throw AVIRAMediaError("export_failed", true, "Android could not open the source photo.")

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        openSource().use { BitmapFactory.decodeStream(it, null, bounds) }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
          throw AVIRAMediaError("export_failed", true, "Android could not read the source photo dimensions.")
        }
        // Decode at most ~2x the output's largest dimension; crop geometry
        // is scaled from source pixels into decoded pixels by ratio.
        val targetMax = maxOf(outputWidth, outputHeight) * 2
        var sampleSize = 1
        while (bounds.outWidth / (sampleSize * 2) >= targetMax && bounds.outHeight / (sampleSize * 2) >= targetMax) {
          sampleSize *= 2
        }
        val options = BitmapFactory.Options().apply { inSampleSize = sampleSize }
        var current = openSource().use { BitmapFactory.decodeStream(it, null, options) }
          ?: throw AVIRAMediaError("export_failed", true, "Android could not decode the source photo.")
        owned.add(current)
        val scaleX = current.width.toDouble() / bounds.outWidth
        val scaleY = current.height.toDouble() / bounds.outHeight

        if (rotation != 0f) {
          val matrix = Matrix().apply { postRotate(rotation) }
          val rotated = Bitmap.createBitmap(current, 0, 0, current.width, current.height, matrix, true)
          owned.add(rotated)
          current = rotated
        }
        // Crop rect is in the rotated frame at source scale; after a
        // quarter turn the frame's axes swap relative to the decode.
        val quarterTurn = ((rotation.roundToInt() % 360) + 360) % 360 == 90 || ((rotation.roundToInt() % 360) + 360) % 360 == 270
        val frameScaleX = if (quarterTurn) scaleY else scaleX
        val frameScaleY = if (quarterTurn) scaleX else scaleY
        val cx = (cropX * frameScaleX).roundToInt().coerceIn(0, current.width - 1)
        val cy = (cropY * frameScaleY).roundToInt().coerceIn(0, current.height - 1)
        val cw = (cropWidth * frameScaleX).roundToInt().coerceIn(1, current.width - cx)
        val ch = (cropHeight * frameScaleY).roundToInt().coerceIn(1, current.height - cy)
        val cropped = Bitmap.createBitmap(current, cx, cy, cw, ch)
        owned.add(cropped)
        current = cropped
        if (current.width != outputWidth || current.height != outputHeight) {
          val scaled = Bitmap.createScaledBitmap(current, outputWidth, outputHeight, true)
          owned.add(scaled)
          current = scaled
        }

        if (saturation != 1.0) {
          val cm = ColorMatrix().apply { setSaturation(saturation.toFloat()) }
          val out = Bitmap.createBitmap(outputWidth, outputHeight, Bitmap.Config.ARGB_8888)
          owned.add(out)
          val paint = Paint().apply { colorFilter = ColorMatrixColorFilter(cm) }
          Canvas(out).drawBitmap(current, 0f, 0f, paint)
          current = out
        }
        val warmth = (temperatureDeltaK / 2000.0).coerceIn(-1.0, 1.0)
        val exposureMul = Math.pow(2.0, exposureEv)
        val rMul = exposureMul * (1.0 + 0.2 * warmth)
        val gMul = exposureMul * (1.0 + 0.05 * warmth)
        val bMul = exposureMul * (1.0 - 0.2 * warmth)
        if (exposureMul != 1.0 || contrast != 1.0 || brightness != 0.0 || warmth != 0.0) {
          val offset = 127.5 * (1.0 - contrast) + brightness * 255.0
          val array = floatArrayOf(
            (rMul * contrast).toFloat(), 0f, 0f, 0f, offset.toFloat(),
            0f, (gMul * contrast).toFloat(), 0f, 0f, offset.toFloat(),
            0f, 0f, (bMul * contrast).toFloat(), 0f, offset.toFloat(),
            0f, 0f, 0f, 1f, 0f,
          )
          val out = Bitmap.createBitmap(outputWidth, outputHeight, Bitmap.Config.ARGB_8888)
          owned.add(out)
          val paint = Paint().apply { colorFilter = ColorMatrixColorFilter(ColorMatrix(array)) }
          Canvas(out).drawBitmap(current, 0f, 0f, paint)
          current = out
        }

        val tempPath = "$outputPath.avira-tmp"
        File(tempPath).delete()
        FileOutputStream(tempPath).use { stream ->
          if (!current.compress(Bitmap.CompressFormat.JPEG, 92, stream)) {
            throw AVIRAMediaError("export_failed", true, "Android could not encode the edited photo.")
          }
        }
        val tempFile = File(tempPath)
        if (tempFile.length() <= 0L) {
          tempFile.delete()
          throw AVIRAMediaError("export_failed", true, "The edited photo is empty.")
        }
        val outputFile = File(outputPath)
        outputFile.delete()
        if (!tempFile.renameTo(outputFile)) {
          tempFile.delete()
          throw AVIRAMediaError("export_failed", true, "Android could not publish the edited photo.")
        }
        promise.resolve(mapOf("outputUri" to outputFile.toURI().toString(), "width" to outputWidth, "height" to outputHeight))
      } catch (error: Throwable) {
        val aviraError = error as? AVIRAMediaError
        promise.reject(aviraError?.aviraCode ?: "export_failed", error.message ?: "Android photo rendering failed.", error)
      } finally {
        owned.forEach { if (!it.isRecycled) it.recycle() }
      }
    }.start()
  }

  /**
   * Save a rendered image into the system gallery via MediaStore. On
   * API 29+ inserting into the app's own MediaStore collection needs no
   * storage permission; below 29 the platform requires WRITE_EXTERNAL_STORAGE,
   * which AVIRA does not request, so the call reports unavailable honestly.
   * There is no Android API for a regular app to set the system wallpaper
   * directly either — the gallery copy is what the user picks from.
   */
  private fun saveToPhotoLibraryInternal(request: Map<String, Any?>, promise: Promise) {
    val context = reactApplicationContext
    if (context == null) { promise.reject("unavailable", "Android React context is unavailable.", null); return }
    val uri = request["uri"] as? String
    if (uri.isNullOrBlank()) { promise.reject("storage", "Photo library save request is missing uri.", null); return }
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
      promise.reject("unavailable", "Saving to the gallery on Android 9 and below requires a storage permission AVIRA does not request.", null); return
    }
    val sourcePath = exportPath(context, uri)
    val sourceFile = sourcePath?.let { File(it) }
    if (sourceFile == null || !sourceFile.exists()) { promise.reject("storage", "The rendered file does not exist.", null); return }
    Thread {
      try {
        val values = ContentValues().apply {
          put(MediaStore.Images.Media.DISPLAY_NAME, sourceFile.name)
          put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
          put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/AVIRA")
          put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val resolver = context.contentResolver
        val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val itemUri = resolver.insert(collection, values)
          ?: throw AVIRAMediaError("storage", true, "Android could not create the gallery entry.")
        try {
          resolver.openOutputStream(itemUri)?.use { out ->
            FileInputStream(sourceFile).use { input -> input.copyTo(out) }
          } ?: throw AVIRAMediaError("storage", true, "Android could not write the gallery copy.")
          val done = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
          resolver.update(itemUri, done, null, null)
        } catch (error: Throwable) {
          resolver.delete(itemUri, null, null)
          throw error
        }
        promise.resolve(mapOf("saved" to true))
      } catch (error: Throwable) {
        val aviraError = error as? AVIRAMediaError
        promise.reject(aviraError?.aviraCode ?: "storage", error.message ?: "Android could not save the image to the gallery.", error)
      }
    }.start()
  }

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

  @ReactMethod
  fun compositionPlayerLoad(playerId: String, spec: ReadableMap, promise: Promise) {
    val view = AVIRACompositionPlayerRegistry.get(playerId)
    if (view == null) {
      promise.resolve(false)
      return
    }
    try {
      val uri = when {
        spec.hasKey("uri") -> spec.getString("uri")
        spec.hasKey("tracks") -> {
          val tracks = spec.getArray("tracks")
          var found: String? = null
          if (tracks != null) {
            for (i in 0 until tracks.size()) {
              val track = tracks.getMap(i)
              if (track != null && track.getString("kind") == "video" && track.hasKey("uri")) {
                found = track.getString("uri")
                break
              }
            }
          }
          found
        }
        else -> null
      } ?: ""
      if (uri.isBlank()) {
        promise.resolve(false)
        return
      }
      val mediaItem = MediaItem.fromUri(uri)
      view.load(mediaItem)
      promise.resolve(true)
    } catch (e: Exception) {
      promise.resolve(false)
    }
  }

  @ReactMethod
  fun compositionPlayerSetPlaying(playerId: String, playing: Boolean) {
    AVIRACompositionPlayerRegistry.get(playerId)?.setPlaying(playing)
  }

  @ReactMethod
  fun compositionPlayerSeek(playerId: String, timeUs: Double) {
    AVIRACompositionPlayerRegistry.get(playerId)?.seek(timeUs.toLong())
  }

}
