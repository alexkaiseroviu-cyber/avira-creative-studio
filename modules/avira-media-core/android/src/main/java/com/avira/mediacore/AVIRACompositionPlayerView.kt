package com.avira.mediacore

import android.content.Context
import android.util.AttributeSet
import android.widget.FrameLayout
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.WritableMap

class AVIRACompositionPlayerView @JvmOverloads constructor(
  context: Context,
  attrs: AttributeSet? = null,
) : FrameLayout(context, attrs) {
  private val playerView: PlayerView
  private var exoPlayer: ExoPlayer? = null
  var playerId: String = ""
    set(value) {
      field = value
      if (value.isNotEmpty()) {
        AVIRACompositionPlayerRegistry.register(this, value)
      }
    }
  var onPlaybackStatus: ((WritableMap) -> Unit)? = null

  init {
    playerView = PlayerView(context)
    playerView.layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
    addView(playerView)
    setBackgroundColor(android.graphics.Color.BLACK)
  }

  fun load(mediaItem: MediaItem) {
    releasePlayer()
    exoPlayer = ExoPlayer.Builder(context).build().also { player ->
      playerView.player = player
      player.setMediaItem(mediaItem)
      player.prepare()
      player.addListener(object : Player.Listener {
        override fun onPlaybackStateChanged(playbackState: Int) {
          emitStatus(didJustFinish = playbackState == Player.STATE_ENDED)
        }
        override fun onIsPlayingChanged(isPlaying: Boolean) {
          emitStatus(false)
        }
      })
      player.playWhenReady = false
    }
    emitStatus(false)
  }

  fun setPlaying(playing: Boolean) {
    exoPlayer?.playWhenReady = playing
    emitStatus(false)
  }

  fun seek(timeUs: Long) {
    exoPlayer?.seekTo(timeUs / 1000)
    emitStatus(false)
  }

  private fun emitStatus(didJustFinish: Boolean) {
    val player = exoPlayer ?: return
    val map = Arguments.createMap().apply {
      putDouble("positionUs", player.currentPosition * 1000.0)
      putDouble("durationUs", (player.duration.takeIf { it > 0 } ?: 0L) * 1000.0)
      putBoolean("isPlaying", player.isPlaying)
      putBoolean("didJustFinish", didJustFinish)
    }
    onPlaybackStatus?.invoke(map)
  }

  private fun releasePlayer() {
    exoPlayer?.release()
    exoPlayer = null
    playerView.player = null
  }

  override fun onDetachedFromWindow() {
    super.onDetachedFromWindow()
    releasePlayer()
    AVIRACompositionPlayerRegistry.unregister(playerId)
  }
}

object AVIRACompositionPlayerRegistry {
  private val views = mutableMapOf<String, AVIRACompositionPlayerView>()

  fun register(view: AVIRACompositionPlayerView, playerId: String) {
    views[playerId] = view
  }

  fun unregister(playerId: String) {
    views.remove(playerId)
  }

  fun get(playerId: String): AVIRACompositionPlayerView? = views[playerId]
}
