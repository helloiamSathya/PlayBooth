package com.sathya.playbooth

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.IBinder
import android.os.SystemClock

/**
 * The lock-screen and notification controls for what the player is showing:
 * title, poster, play/pause, 10 s back and forward, and a seek bar.
 * Button presses go back to the Flutter player through [onCommand].
 */
object PlayerSession {
    private const val CHANNEL = "playback"
    const val NOTIFICATION_ID = 1

    var onCommand: ((String, Long?) -> Unit)? = null
    var notification: Notification? = null
        private set

    private var session: MediaSession? = null
    private var serviceStarted = false
    private var posterPath: String? = null
    private var poster: Bitmap? = null

    private val callback = object : MediaSession.Callback() {
        override fun onPlay() = send("play")
        override fun onPause() = send("pause")
        override fun onSeekTo(pos: Long) = send("seek", pos)
        override fun onFastForward() = send("forward")
        override fun onRewind() = send("back")
        override fun onCustomAction(action: String, extras: android.os.Bundle?) = send(action)
    }

    fun command(action: String) = send(action)

    private fun send(command: String, arg: Long? = null) {
        onCommand?.invoke(command, arg)
    }

    fun update(
        context: Context,
        title: String,
        subtitle: String,
        posterFile: String?,
        playing: Boolean,
        position: Long,
        duration: Long,
        speed: Float,
    ) {
        val app = context.applicationContext
        val s = session ?: MediaSession(app, "PlayBooth").also {
            it.setCallback(callback)
            it.isActive = true
            session = it
        }
        if (posterFile != posterPath) {
            posterPath = posterFile
            poster = posterFile?.let(::loadPoster)
        }

        s.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, duration)
                .apply { poster?.let { putBitmap(MediaMetadata.METADATA_KEY_ART, it) } }
                .build(),
        )
        s.setPlaybackState(
            PlaybackState.Builder()
                .setActions(
                    PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                        PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SEEK_TO or
                        PlaybackState.ACTION_FAST_FORWARD or PlaybackState.ACTION_REWIND,
                )
                .addCustomAction("back", "Back 10 seconds", android.R.drawable.ic_media_rew)
                .addCustomAction("forward", "Forward 10 seconds", android.R.drawable.ic_media_ff)
                .setState(
                    if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                    position,
                    if (playing) speed else 0f,
                    SystemClock.elapsedRealtime(),
                )
                .build(),
        )

        notification = build(app, s, title, subtitle, playing)
        if (!serviceStarted) {
            // Started while the app is in front; the service keeps playback going once the screen locks.
            serviceStarted = true
            app.startForegroundService(Intent(app, PlaybackService::class.java))
        } else {
            app.getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, notification)
        }
    }

    fun end(context: Context) {
        val app = context.applicationContext
        if (serviceStarted) {
            serviceStarted = false
            app.stopService(Intent(app, PlaybackService::class.java))
        }
        session?.release()
        session = null
        notification = null
        posterPath = null
        poster = null
    }

    private fun build(app: Context, s: MediaSession, title: String, subtitle: String, playing: Boolean): Notification {
        val manager = app.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL) == null) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Playback", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Controls for the video that is playing"
                    setShowBadge(false)
                },
            )
        }
        fun action(icon: Int, label: String, command: String) = Notification.Action.Builder(
            Icon.createWithResource(app, icon),
            label,
            PendingIntent.getService(
                app,
                command.hashCode(),
                Intent(app, PlaybackService::class.java).setAction(command),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            ),
        ).build()

        val open = PendingIntent.getActivity(
            app,
            0,
            Intent(app, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return Notification.Builder(app, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setLargeIcon(poster)
            .setContentIntent(open)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setOngoing(playing)
            .addAction(action(android.R.drawable.ic_media_rew, "Back 10 seconds", "back"))
            .addAction(
                if (playing) action(android.R.drawable.ic_media_pause, "Pause", "pause")
                else action(android.R.drawable.ic_media_play, "Play", "play"),
            )
            .addAction(action(android.R.drawable.ic_media_ff, "Forward 10 seconds", "forward"))
            .setStyle(Notification.MediaStyle().setMediaSession(s.sessionToken).setShowActionsInCompactView(0, 1, 2))
            .build()
    }

    /** A poster scaled down to about 512 px: the lock screen needs no more. */
    private fun loadPoster(path: String): Bitmap? = try {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= 512 && bounds.outHeight / (sample * 2) >= 512) sample *= 2
        BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
    } catch (_: Exception) {
        null
    }
}

/** Keeps the app alive with the screen locked while a video plays, and receives the notification's buttons. */
class PlaybackService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = PlayerSession.notification
        if (n == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        startForeground(PlayerSession.NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        intent?.action?.let(PlayerSession::command)
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Swiping the app away stops the video, so the controls go too.
        PlayerSession.end(this)
        stopSelf()
    }
}
