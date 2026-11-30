package com.avira.mediacore

/**
 * Scaffold for the future React Native/Expo native module.
 * MediaCodec, SurfaceTexture, JNI, and the shared C++ core will be connected
 * in the native-build phase. The TypeScript fallback remains authoritative now.
 */
class AVIRAMediaCoreModule {
  fun getCapabilities(): Map<String, Boolean> = mapOf(
    "decoding" to false,
    "proxyGeneration" to false,
    "compositing" to false,
    "audioMixing" to false,
    "productionExport" to false,
  )

  fun renderPreview(request: Map<String, Any?>): Result<Map<String, Any?>> = Result.failure(
    IllegalStateException("Native preview adapter is not compiled yet.")
  )

  fun prepareProxy(request: Map<String, Any?>): Result<Map<String, Any?>> = Result.failure(
    IllegalStateException("Native proxy adapter is not compiled yet.")
  )

  fun exportProject(request: Map<String, Any?>): Result<Map<String, Any?>> = Result.failure(
    IllegalStateException("Native export adapter is not compiled yet.")
  )
}
