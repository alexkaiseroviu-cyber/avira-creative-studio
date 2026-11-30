package com.avira.mediacore

/**
 * Scaffold for the future React Native/Expo native module.
 * MediaCodec, SurfaceTexture, JNI, and the shared C++ core will be connected
 * in the native-build phase. The TypeScript fallback remains authoritative now.
 */
class AVIRAMediaCoreModule {
  class AVIRAMediaError(
    val aviraCode: String,
    val recoverable: Boolean,
    override val message: String,
  ) : IllegalStateException(message)

  fun getCapabilities(): Map<String, Boolean> = mapOf(
    "decoding" to false,
    "proxyGeneration" to false,
    "compositing" to false,
    "audioMixing" to false,
    "productionExport" to false,
  )

  fun renderPreview(request: Map<String, Any?>): Result<Map<String, Any?>> = Result.failure(
    AVIRAMediaError("preview_failed", true, "Native preview adapter is not compiled yet.")
  )

  fun prepareProxy(request: Map<String, Any?>): Result<Map<String, Any?>> = Result.failure(
    AVIRAMediaError("proxy_failed", true, "Native proxy adapter is not compiled yet.")
  )

  fun exportProject(request: Map<String, Any?>): Result<Map<String, Any?>> = Result.failure(
    AVIRAMediaError("export_failed", true, "Native export adapter is not compiled yet.")
  )
}
