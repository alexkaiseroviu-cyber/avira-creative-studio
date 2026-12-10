package com.avira.mediacore

import com.facebook.react.uimanager.SimpleViewManager
import com.facebook.react.uimanager.ThemedReactContext
import com.facebook.react.uimanager.annotations.ReactProp

class AVIRACompositionPlayerViewManager : SimpleViewManager<AVIRACompositionPlayerView>() {
  override fun getName(): String = "AVIRACompositionPlayerView"

  override fun createViewInstance(reactContext: ThemedReactContext): AVIRACompositionPlayerView {
    return AVIRACompositionPlayerView(reactContext)
  }

  @ReactProp(name = "playerId")
  fun setPlayerId(view: AVIRACompositionPlayerView, playerId: String?) {
    view.playerId = playerId ?: ""
  }

  @ReactProp(name = "playing")
  fun setPlaying(view: AVIRACompositionPlayerView, playing: Boolean) {
    view.setPlaying(playing)
  }

  override fun getExportedCustomDirectEventTypeConstants(): Map<String, Any> {
    return mapOf(
      "onPlaybackStatus" to mapOf(
        "registrationName" to "onPlaybackStatus"
      )
    )
  }
}
