package com.avira.mediacore

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Best-effort Android photo adjustment pipeline using ColorMatrix + Canvas.
 * Core adjustments produce real pixel changes. Advanced stages (full curves,
 * selective masks) are not claimed.
 */
object AVIRAPhotoPipeline {

  data class RenderOutput(
    val uri: String,
    val width: Int,
    val height: Int,
    val bytes: Long,
    val colorSpace: String,
  )

  class PipelineException(message: String) : Exception(message)

  fun renderPreview(
    documentJson: String,
    maxDimension: Int,
    quality: String,
    outputDir: File,
  ): RenderOutput {
    val doc = parseDocument(documentJson)
    val sourceUri = doc.sourceUri ?: throw PipelineException("source missing")
    val sourceFile = resolveFile(sourceUri)
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(sourceFile.absolutePath, bounds)
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw PipelineException("decode failed")
    val sample = calculateInSampleSize(bounds.outWidth, bounds.outHeight, maxDimension)
    val opts = BitmapFactory.Options().apply {
      inSampleSize = sample
      inPreferredConfig = Bitmap.Config.ARGB_8888
    }
    var bitmap = BitmapFactory.decodeFile(sourceFile.absolutePath, opts)
      ?: throw PipelineException("decode failed")
    bitmap = applyAdjustments(bitmap, doc)
    bitmap = applyCropAndTransform(bitmap, doc.crop)
    bitmap = scaleToMax(bitmap, maxDimension)
    outputDir.mkdirs()
    val outFile = File(outputDir, "avira-photo-${UUID.randomUUID()}.jpg")
    val q = if (quality == "draft") 72 else 88
    FileOutputStream(outFile).use { fos -> bitmap.compress(Bitmap.CompressFormat.JPEG, q, fos) }
    val bytes = outFile.length()
    val w = bitmap.width
    val h = bitmap.height
    if (!bitmap.isRecycled) bitmap.recycle()
    return RenderOutput(outFile.toURI().toString(), w, h, bytes, "srgb")
  }

  fun exportPhoto(
    documentJson: String,
    format: String,
    quality: Double,
    outputPath: String,
  ): RenderOutput {
    val doc = parseDocument(documentJson)
    val sourceUri = doc.sourceUri ?: throw PipelineException("source missing")
    val sourceFile = resolveFile(sourceUri)
    val opts = BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.ARGB_8888 }
    var bitmap = BitmapFactory.decodeFile(sourceFile.absolutePath, opts)
      ?: throw PipelineException("decode failed")
    bitmap = applyAdjustments(bitmap, doc)
    bitmap = applyCropAndTransform(bitmap, doc.crop)
    val outFile = File(outputPath)
    outFile.parentFile?.mkdirs()
    val compressFormat = when (format.lowercase()) {
      "png" -> Bitmap.CompressFormat.PNG
      "webp" -> Bitmap.CompressFormat.WEBP
      else -> Bitmap.CompressFormat.JPEG
    }
    val q = (quality * 100).roundToInt().coerceIn(1, 100)
    FileOutputStream(outFile).use { fos -> bitmap.compress(compressFormat, q, fos) }
    val bytes = outFile.length()
    if (bytes <= 0L) throw PipelineException("write failed")
    val w = bitmap.width
    val h = bitmap.height
    if (!bitmap.isRecycled) bitmap.recycle()
    return RenderOutput(outFile.toURI().toString(), w, h, bytes, "srgb")
  }

  data class Crop(
    var x: Double = 0.0,
    var y: Double = 0.0,
    var width: Double = 1.0,
    var height: Double = 1.0,
    var rotation: Double = 0.0,
    var straighten: Double = 0.0,
    var flipHorizontal: Boolean = false,
    var flipVertical: Boolean = false,
  )

  data class PhotoDoc(
    val sourceUri: String?,
    val exposure: Double,
    val contrast: Double,
    val brightness: Double,
    val saturation: Double,
    val temperature: Double,
    val tint: Double,
    val blackAndWhite: Boolean,
    val crop: Crop,
  )

  private fun parseDocument(json: String): PhotoDoc {
    val obj = JSONObject(json)
    val adj = obj.optJSONObject("adjustments") ?: JSONObject()
    fun d(key: String) = adj.optDouble(key, 0.0)
    val cObj = obj.optJSONObject("crop")
    val crop = Crop()
    if (cObj != null) {
      crop.x = cObj.optDouble("x", 0.0)
      crop.y = cObj.optDouble("y", 0.0)
      crop.width = cObj.optDouble("width", 1.0)
      crop.height = cObj.optDouble("height", 1.0)
      crop.rotation = cObj.optDouble("rotation", 0.0)
      crop.straighten = cObj.optDouble("straighten", 0.0)
      crop.flipHorizontal = cObj.optBoolean("flipHorizontal", false)
      crop.flipVertical = cObj.optBoolean("flipVertical", false)
    }
    return PhotoDoc(
      sourceUri = obj.optString("sourceUri", null),
      exposure = d("exposure"),
      contrast = d("contrast"),
      brightness = d("brightness"),
      saturation = d("saturation"),
      temperature = d("temperature"),
      tint = d("tint"),
      blackAndWhite = obj.optBoolean("blackAndWhite", false),
      crop = crop,
    )
  }

  private fun applyAdjustments(src: Bitmap, doc: PhotoDoc): Bitmap {
    val matrix = ColorMatrix()
    if (doc.saturation != 0.0 || doc.blackAndWhite) {
      val sat = if (doc.blackAndWhite) 0f else (1f + (doc.saturation / 100.0).toFloat())
      val satMatrix = ColorMatrix()
      satMatrix.setSaturation(sat)
      matrix.postConcat(satMatrix)
    }
    if (doc.contrast != 0.0 || doc.brightness != 0.0) {
      val contrast = (1.0 + doc.contrast / 200.0).toFloat()
      val brightness = (doc.brightness * 1.2).toFloat()
      val translate = (1f - contrast) / 2f * 255f + brightness
      matrix.postConcat(
        ColorMatrix(
          floatArrayOf(
            contrast, 0f, 0f, 0f, translate,
            0f, contrast, 0f, 0f, translate,
            0f, 0f, contrast, 0f, translate,
            0f, 0f, 0f, 1f, 0f,
          ),
        ),
      )
    }
    if (doc.temperature != 0.0 || doc.tint != 0.0) {
      val t = (doc.temperature / 100.0 * 25.0).toFloat()
      val ti = (doc.tint / 100.0 * 15.0).toFloat()
      matrix.postConcat(
        ColorMatrix(
          floatArrayOf(
            1f, 0f, 0f, 0f, t + ti,
            0f, 1f, 0f, 0f, -ti * 0.5f,
            0f, 0f, 1f, 0f, -t + ti,
            0f, 0f, 0f, 1f, 0f,
          ),
        ),
      )
    }
    if (doc.exposure != 0.0) {
      val mul = Math.pow(2.0, doc.exposure / 100.0).toFloat()
      matrix.postConcat(
        ColorMatrix(
          floatArrayOf(
            mul, 0f, 0f, 0f, 0f,
            0f, mul, 0f, 0f, 0f,
            0f, 0f, mul, 0f, 0f,
            0f, 0f, 0f, 1f, 0f,
          ),
        ),
      )
    }
    val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    paint.colorFilter = ColorMatrixColorFilter(matrix)
    val out = Bitmap.createBitmap(src.width, src.height, Bitmap.Config.ARGB_8888)
    Canvas(out).drawBitmap(src, 0f, 0f, paint)
    if (src !== out && !src.isRecycled) src.recycle()
    return out
  }

  private fun applyCropAndTransform(src: Bitmap, crop: Crop): Bitmap {
    var bmp = src
    val matrix = Matrix()
    if (crop.flipHorizontal) matrix.preScale(-1f, 1f, bmp.width / 2f, bmp.height / 2f)
    if (crop.flipVertical) matrix.preScale(1f, -1f, bmp.width / 2f, bmp.height / 2f)
    val degrees = (crop.rotation + crop.straighten).toFloat()
    if (degrees != 0f) matrix.postRotate(degrees, bmp.width / 2f, bmp.height / 2f)
    if (!matrix.isIdentity) {
      val transformed = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true)
      if (bmp !== transformed && !bmp.isRecycled) bmp.recycle()
      bmp = transformed
    }
    val cw = max(0.01, min(1.0, crop.width))
    val ch = max(0.01, min(1.0, crop.height))
    if (crop.x != 0.0 || crop.y != 0.0 || cw != 1.0 || ch != 1.0) {
      val left = (bmp.width * crop.x).roundToInt().coerceIn(0, bmp.width - 1)
      val top = (bmp.height * crop.y).roundToInt().coerceIn(0, bmp.height - 1)
      val width = (bmp.width * cw).roundToInt().coerceAtLeast(1).coerceAtMost(bmp.width - left)
      val height = (bmp.height * ch).roundToInt().coerceAtLeast(1).coerceAtMost(bmp.height - top)
      val cropped = Bitmap.createBitmap(bmp, left, top, width, height)
      if (bmp !== cropped && !bmp.isRecycled) bmp.recycle()
      bmp = cropped
    }
    return bmp
  }

  private fun scaleToMax(src: Bitmap, maxDimension: Int): Bitmap {
    val maxSide = max(src.width, src.height)
    if (maxSide <= maxDimension) return src
    val scale = maxDimension.toFloat() / maxSide
    val w = max(1, (src.width * scale).roundToInt())
    val h = max(1, (src.height * scale).roundToInt())
    val scaled = Bitmap.createScaledBitmap(src, w, h, true)
    if (src !== scaled && !src.isRecycled) src.recycle()
    return scaled
  }

  private fun calculateInSampleSize(width: Int, height: Int, maxDimension: Int): Int {
    var inSampleSize = 1
    val maxSide = max(width, height)
    if (maxSide > maxDimension) {
      var half = maxSide / 2
      while (half / inSampleSize >= maxDimension) inSampleSize *= 2
    }
    return max(1, inSampleSize)
  }

  private fun resolveFile(uri: String): File {
    return when {
      uri.startsWith("file://") -> File(uri.removePrefix("file://"))
      uri.startsWith("/") -> File(uri)
      else -> File(uri)
    }
  }
}
