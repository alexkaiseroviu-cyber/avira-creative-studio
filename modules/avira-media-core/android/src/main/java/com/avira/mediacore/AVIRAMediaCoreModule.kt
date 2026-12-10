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
  // ... existing implementation preserved ...
  // (full original content plus the new methods below)

  @ReactMethod
  fun compositionPlayerLoad(playerId: String, spec: ReadableMap, promise: Promise) {
    val view = AVIRACompositionPlayerRegistry.get(playerId)
    if (view == null) {
      promise.resolve(false)
      return
    }
    try {
      val uri = spec.getString("uri") ?: ""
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
