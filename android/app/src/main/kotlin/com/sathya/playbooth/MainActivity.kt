package com.sathya.playbooth

import android.app.PictureInPictureParams
import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.util.Rational
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    // Android's Wi-Fi drops broadcast packets unless an app holds this lock.
    // Sync discovery needs them, so the PC can find the phone on its own.
    private var multicastLock: WifiManager.MulticastLock? = null

    // The player turns picture-in-picture on only while a video is open,
    // so leaving the library for the home screen still closes the app normally.
    private var player: MethodChannel? = null
    private var pipEnabled = false
    private var pipAspect = Rational(16, 9)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "playbooth/frames")
            .setMethodCallHandler { call, result ->
                val path = call.argument<String>("path")
                val places = call.argument<List<Double>>("places")
                if (call.method != "grab" || path == null || places == null) {
                    result.notImplemented()
                } else {
                    thread(priority = Thread.MIN_PRIORITY) {
                        val image = grabFrame(path, places)
                        runOnUiThread { result.success(image) }
                    }
                }
            }
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "playbooth/player")
        player = channel
        PlayerSession.onCommand = { command, arg ->
            runOnUiThread { channel.invokeMethod("command", mapOf("command" to command, "arg" to arg)) }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setPip" -> {
                    pipEnabled = call.argument<Boolean>("enabled") == true
                    val w = call.argument<Int>("width") ?: 16
                    val h = call.argument<Int>("height") ?: 9
                    // Android refuses shapes wider than 2.39:1 or taller than 1:2.39.
                    pipAspect = when {
                        w <= 0 || h <= 0 -> Rational(16, 9)
                        w * 100 > h * 239 -> Rational(239, 100)
                        h * 100 > w * 239 -> Rational(100, 239)
                        else -> Rational(w, h)
                    }
                    setPictureInPictureParams(pipParams())
                    result.success(null)
                }
                "update" -> {
                    PlayerSession.update(
                        this,
                        title = call.argument<String>("title") ?: "",
                        subtitle = call.argument<String>("subtitle") ?: "",
                        posterFile = call.argument<String>("poster"),
                        playing = call.argument<Boolean>("playing") == true,
                        position = call.argument<Number>("position")?.toLong() ?: 0L,
                        duration = call.argument<Number>("duration")?.toLong() ?: 0L,
                        speed = call.argument<Number>("speed")?.toFloat() ?: 1f,
                    )
                    result.success(null)
                }
                "end" -> {
                    PlayerSession.end(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** A JPEG from the video, or null when Android cannot read this kind of file. */
    private fun grabFrame(path: String, places: List<Double>): ByteArray? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(path)
            val length = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            // Black and blurred pictures compress to very little, so the largest one has the most to show.
            places.mapNotNull { place ->
                retriever.getScaledFrameAtTime(
                    (length * place * 1000).toLong(),
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    960,
                    960,
                )?.let { frame ->
                    ByteArrayOutputStream().also { frame.compress(Bitmap.CompressFormat.JPEG, 85, it) }.toByteArray()
                }
            }.maxByOrNull { it.size }?.takeIf { it.size > 12_000 }
        } catch (e: Exception) {
            null
        } finally {
            retriever.release()
        }
    }

    private fun pipParams(): PictureInPictureParams = PictureInPictureParams.Builder()
        .setAspectRatio(pipAspect)
        .apply { if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) setAutoEnterEnabled(pipEnabled) }
        .build()

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Android 12+ enters on its own (auto-enter); older versions need asking.
        if (pipEnabled && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enterPictureInPictureMode(pipParams())
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        // Closing the small window stops the activity; opening it back to full size does not.
        val closed = !isInPictureInPictureMode && !lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
        player?.invokeMethod("pip", mapOf("on" to isInPictureInPictureMode, "closed" to closed))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        multicastLock = wifi.createMulticastLock("playbooth-sync").apply {
            setReferenceCounted(false)
        }
    }

    override fun onResume() {
        super.onResume()
        multicastLock?.acquire()
    }

    override fun onPause() {
        // Released in the background to save battery.
        multicastLock?.release()
        super.onPause()
    }

    override fun onDestroy() {
        PlayerSession.onCommand = null
        PlayerSession.end(this)
        super.onDestroy()
    }
}
