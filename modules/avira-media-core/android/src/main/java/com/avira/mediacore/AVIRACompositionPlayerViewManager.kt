package com.avira.mediacore

import com.facebook.react.uimanager.SimpleViewManager
import com.facebook.react.uimanager.ThemedReactContext
import com.facebook.react.uimanager.annotations.ReactProp
import com.facebook.react.uimanager.events.RCTEventEmitter

class AVIRACompositionPlayerViewManager : SimpleViewManager<AVIRACompositionPlayerView>() {
  override fun getName(): String = "AVIRACompositionPlayerView"

  override fun createViewInstance(reactContext: ThemedReactContext): AVIRACompositionPlayerView {
    val view = AVIRACompositionPlayerView(reactContext)
    view.onPlaybackStatus = { event ->
      if (view.id != android.view.View.NO_ID) {
        reactContext.getJSModule(RCTEventEmitter::class.java)
          .receiveEvent(view.id, "onPlaybackStatus", event)
      }
    }
    return view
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
