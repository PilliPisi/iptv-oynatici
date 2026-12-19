package __PKG__

import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.TextView
import android.widget.Toast
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import androidx.media3.ui.PlayerView
import org.json.JSONArray
import org.json.JSONObject

/** TV oynatıcısı: Android'in kendi (YouTube/Netflix tarzı) oynatıcı bileşeni. */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class PlayerActivity : Activity() {
    private lateinit var player: ExoPlayer
    private lateinit var view: PlayerView
    private lateinit var titleView: TextView

    private val urls = ArrayList<List<String>>()
    private val titles = ArrayList<String>()
    private val subs = ArrayList<String>()
    private val live = ArrayList<Boolean>()
    private val altIdx = HashMap<Int, Int>()

    private val prog = HashMap<Int, LongArray>()
    private val durs = HashMap<Int, Long>()
    private val liveMs = HashMap<Int, Long>()
    private val tr = HashSet<Int>()
    private val handler = Handler(Looper.getMainLooper())
    private var resultSent = false

    // sarma durumu
    private var seekTarget = 0L
    private var lastSeekAt = 0L
    private var lastApply = 0L
    private var holdStart = 0L
    private var lastRep = 0L

    private val ticker = object : Runnable {
        override fun run() {
            record()
            handler.postDelayed(this, 5000)
        }
    }

    private fun mediaItem(i: Int, alt: Int): MediaItem {
        val md = MediaMetadata.Builder().setTitle(titles[i]).setSubtitle(subs[i]).build()
        return MediaItem.Builder().setUri(urls[i][alt]).setMediaMetadata(md).build()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val data = JSONObject(PlayerData.json ?: "{}")
        val arr = data.optJSONArray("items") ?: JSONArray()
        val start = data.optInt("index", 0)
        val startMs = ArrayList<Long>()
        for (k in 0 until arr.length()) {
            val o = arr.getJSONObject(k)
            val u = o.getJSONArray("urls")
            urls.add((0 until u.length()).map { u.getString(it) })
            titles.add(o.optString("title"))
            subs.add(o.optString("sub"))
            live.add(o.optBoolean("live"))
            startMs.add(o.optLong("start", 0))
        }
        if (urls.isEmpty()) {
            finish()
            return
        }
        val isLive = live[start.coerceIn(0, urls.size - 1)]

        val http = DefaultHttpDataSource.Factory()
            .setUserAgent("VLC/3.0.20 LibVLC/3.0.20")
            .setAllowCrossProtocolRedirects(true)
            .setConnectTimeoutMs(15000)
            .setReadTimeoutMs(20000)
        val renderers = DefaultRenderersFactory(this)
            .setEnableDecoderFallback(true)
            .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_OFF)
        val selector = DefaultTrackSelector(this)
        selector.parameters = selector.buildUponParameters()
            .setPreferredTextLanguage("tr")
            .setPreferredAudioLanguage("tr")
            .build()
        val load = DefaultLoadControl.Builder()
            .setBufferDurationsMs(15000, 50000, 1500, 3000)
            .setTargetBufferBytes(40 * 1024 * 1024)
            .setPrioritizeTimeOverSizeThresholds(false)
            .build()
        player = ExoPlayer.Builder(this, renderers)
            .setMediaSourceFactory(DefaultMediaSourceFactory(http))
            .setTrackSelector(selector)
            .setLoadControl(load)
            .setSeekBackIncrementMs(10000)
            .setSeekForwardIncrementMs(10000)
            .build()

        val root = FrameLayout(this)
        root.setBackgroundColor(Color.BLACK)
        view = PlayerView(this)
        view.player = player
        view.setShowBuffering(PlayerView.SHOW_BUFFERING_WHEN_PLAYING)
        view.controllerShowTimeoutMs = 6000
        view.controllerHideOnTouch = true
        view.setShowNextButton(true)
        view.setShowPreviousButton(true)
        root.addView(view, FrameLayout.LayoutParams(-1, -1))

        titleView = TextView(this)
        titleView.setTextColor(Color.WHITE)
        titleView.textSize = 22f
        titleView.typeface = Typeface.DEFAULT_BOLD
        titleView.setShadowLayer(8f, 0f, 0f, Color.BLACK)
        titleView.setPadding(48, 32, 48, 0)
        titleView.gravity = Gravity.START
        root.addView(titleView, FrameLayout.LayoutParams(-1, -2))
        setContentView(root)

        view.setControllerVisibilityListener(PlayerView.ControllerVisibilityListener { vis ->
            titleView.visibility = if (vis == View.VISIBLE) View.VISIBLE else View.INVISIBLE
            if (vis == View.VISIBLE && !curLive()) {
                handler.post { view.findViewById<View>(androidx.media3.ui.R.id.exo_progress)?.requestFocus() }
            }
        })

        player.addListener(object : Player.Listener {
            override fun onMediaItemTransition(item: MediaItem?, reason: Int) {
                val i = player.currentMediaItemIndex
                if (i >= 0 && i < titles.size) {
                    titleView.text = if (subs[i].isEmpty()) titles[i] else titles[i] + "  ·  " + subs[i]
                }
            }

            override fun onPositionDiscontinuity(
                oldPosition: Player.PositionInfo,
                newPosition: Player.PositionInfo,
                reason: Int
            ) {
                val o = oldPosition.mediaItemIndex
                if (o != newPosition.mediaItemIndex && o in 0 until live.size && !live[o]) {
                    val d = durs[o] ?: 0L
                    if (d > 0) {
                        prog[o] = if (reason == Player.DISCONTINUITY_REASON_AUTO_TRANSITION)
                            longArrayOf(d, d) else longArrayOf(oldPosition.positionMs, d)
                    }
                }
            }

            override fun onPlaybackStateChanged(state: Int) {
                val i = player.currentMediaItemIndex
                if (state == Player.STATE_READY && i >= 0) {
                    val d = player.duration
                    if (d > 0 && d != C.TIME_UNSET) durs[i] = d
                }
                if (state == Player.STATE_ENDED && i >= 0 && !live[i]) {
                    val d = durs[i] ?: player.duration
                    if (d > 0 && d != C.TIME_UNSET) prog[i] = longArrayOf(d, d)
                }
            }

            override fun onTracksChanged(tracks: androidx.media3.common.Tracks) {
                val i = player.currentMediaItemIndex
                for (g in tracks.groups) {
                    if (g.type != C.TRACK_TYPE_TEXT) continue
                    for (k in 0 until g.length) {
                        val l = g.getTrackFormat(k).language ?: continue
                        if (l == "tr" || l == "tur" || l.startsWith("tr-")) tr.add(i)
                    }
                }
            }

            override fun onPlayerError(error: PlaybackException) {
                val i = player.currentMediaItemIndex
                val n = (altIdx[i] ?: 0) + 1
                if (i >= 0 && n < urls[i].size) {
                    altIdx[i] = n
                    val pos = player.currentPosition
                    player.replaceMediaItem(i, mediaItem(i, n))
                    player.prepare()
                    player.seekTo(i, if (live[i]) C.TIME_UNSET else pos)
                    player.play()
                } else {
                    Toast.makeText(this@PlayerActivity, "Yayın açılamadı", Toast.LENGTH_LONG).show()
                }
            }
        })

        player.setMediaItems((0 until urls.size).map { mediaItem(it, 0) }, false)
        if (isLive) player.repeatMode = Player.REPEAT_MODE_ALL
        val si = start.coerceIn(0, urls.size - 1)
        player.seekTo(si, if (startMs[si] > 0) startMs[si] else C.TIME_UNSET)
        titleView.text = if (subs[si].isEmpty()) titles[si] else titles[si] + "  ·  " + subs[si]
        player.prepare()
        player.playWhenReady = true
        view.requestFocus()
        handler.postDelayed(ticker, 5000)
    }

    private fun curLive(): Boolean {
        val i = player.currentMediaItemIndex
        return i in 0 until live.size && live[i]
    }

    private fun record() {
        val i = player.currentMediaItemIndex
        if (i < 0 || i >= live.size) return
        if (live[i]) {
            if (player.isPlaying) liveMs[i] = (liveMs[i] ?: 0L) + 5000
        } else {
            val d = player.duration
            if (d > 0 && d != C.TIME_UNSET) {
                durs[i] = d
                prog[i] = longArrayOf(player.currentPosition, d)
            }
        }
    }

    private fun moveSeek(forward: Boolean, secs: Double) {
        val now = System.currentTimeMillis()
        val base = if (now - lastSeekAt < 1500) seekTarget else player.currentPosition
        val d = player.duration
        var t = base + ((if (forward) secs else -secs) * 1000).toLong()
        if (t < 0) t = 0
        if (d > 0 && d != C.TIME_UNSET && t > d) t = d
        seekTarget = t
        lastSeekAt = now
        if (now - lastApply > 250) {
            lastApply = now
            player.seekTo(t)
        }
        handler.removeCallbacks(commit)
        handler.postDelayed(commit, 350)
    }

    private val commit = Runnable { player.seekTo(seekTarget) }

    override fun dispatchKeyEvent(e: KeyEvent): Boolean {
        val k = e.keyCode
        if (e.action == KeyEvent.ACTION_DOWN &&
            (k == KeyEvent.KEYCODE_CHANNEL_UP || k == KeyEvent.KEYCODE_CHANNEL_DOWN)) {
            if (k == KeyEvent.KEYCODE_CHANNEL_UP) player.seekToNextMediaItem()
            else player.seekToPreviousMediaItem()
            return true
        }
        val onBar = view.isControllerFullyVisible &&
            currentFocus?.id == androidx.media3.ui.R.id.exo_progress
        if (onBar) {
            if ((k == KeyEvent.KEYCODE_DPAD_LEFT || k == KeyEvent.KEYCODE_DPAD_RIGHT) && !curLive()) {
                val fwd = k == KeyEvent.KEYCODE_DPAD_RIGHT
                view.showController()
                val now = System.currentTimeMillis()
                if (e.action == KeyEvent.ACTION_DOWN) {
                    if (e.repeatCount == 0) {
                        holdStart = now
                        lastRep = now
                        moveSeek(fwd, 10.0)
                    } else {
                        val dt = (now - lastRep) / 1000.0
                        lastRep = now
                        val tier = ((now - holdStart) / 5000).toInt() + 1
                        moveSeek(fwd, 10.0 * minOf(tier, 6) * dt)
                    }
                }
                return true
            }
            if (k == KeyEvent.KEYCODE_DPAD_CENTER || k == KeyEvent.KEYCODE_ENTER ||
                k == KeyEvent.KEYCODE_NUMPAD_ENTER) {
                if (e.action == KeyEvent.ACTION_DOWN && e.repeatCount == 0) {
                    if (player.isPlaying) player.pause() else player.play()
                    view.showController()
                }
                return true
            }
        }
        return super.dispatchKeyEvent(e)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (view.isControllerFullyVisible) {
            view.hideController()
        } else {
            finishWithResult()
        }
    }

    private fun finishWithResult() {
        record()
        buildResult()
        finish()
    }

    private fun buildResult() {
        val o = JSONObject()
        val p = JSONObject()
        for ((i, v) in prog) p.put(i.toString(), JSONArray().put(v[0]).put(v[1]))
        o.put("prog", p)
        val l = JSONArray()
        for ((i, ms) in liveMs) if (ms >= 8000) l.put(i)
        o.put("live", l)
        val t = JSONArray()
        for (i in tr) t.put(i)
        o.put("tr", t)
        PlayerData.result = o.toString()
        resultSent = true
    }

    override fun onStop() {
        super.onStop()
        if (!resultSent) {
            record()
            buildResult()
        }
        player.pause()
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        if (!resultSent) {
            try { buildResult() } catch (_: Exception) {}
        }
        player.release()
        super.onDestroy()
    }
}
