package com.mayajaal.online

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import java.io.File

/** Explicit audio-only playback of a completed local MayaJaal download.
 * No remote URL, account identifier or media title is published on the lock screen.
 * Not a replacement for the existing streaming player.
 */
class MayaOfflineAudioService : Service() {
    companion object {
        const val CHANNEL = "maya_offline_audio_v1"
        const val NOTICE = 4913
        const val PLAY_FILE = "com.mayajaal.online.OFFLINE_AUDIO"
        private const val PLAY = "com.mayajaal.online.AUDIO_PLAY"
        private const val PAUSE = "com.mayajaal.online.AUDIO_PAUSE"
        private const val STOP = "com.mayajaal.online.AUDIO_STOP"
    }

    private var player: MediaPlayer? = null
    private var prepared = false
    private var wanted = false
    private var focusGranted = false
    private var focusRequest: AudioFocusRequest? = null
    private lateinit var session: MediaSession
    private lateinit var audio: AudioManager
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS -> { wanted = false; focusGranted = false; stopSelf() }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT, AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                focusGranted = false
                pausePlayback(false)
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                focusGranted = true
                if (wanted) startPlayback()
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        audio = getSystemService(AudioManager::class.java)
        session = MediaSession(this, "MayaOfflineAudio")
        session.setCallback(object : MediaSession.Callback() {
            override fun onPlay() { requestPlay() }
            override fun onPause() { pausePlayback(true) }
            override fun onStop() { stopSelf() }
            override fun onSeekTo(pos: Long) {
                val current = player ?: return
                if (!prepared) return
                try {
                    current.seekTo(pos.coerceIn(0, current.duration.toLong()).toInt())
                    publishState()
                } catch (_: Exception) {}
            }
        })
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(CHANNEL, "Offline audio", NotificationManager.IMPORTANCE_LOW)
            channel.description = "Audio playback that you explicitly start from Downloads"
            channel.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            PLAY_FILE -> {
                val path = intent.getStringExtra("path")
                if (path == null) { stopSelf(); return START_NOT_STICKY }
                try {
                    // Check again at the service boundary. Only finished app-private files.
                    val root = File(filesDir, "downloads").canonicalFile
                    val file = File(path).canonicalFile
                    require(file.path.startsWith(root.path + File.separator) && file.isFile &&
                        file.length() > 0 && file.extension.lowercase() in setOf("mp4","mkv","webm","mov","mp3","m4a","aac","ogg","opus","wav","flac"))
                    releasePlayer()
                    wanted = true
                    session.isActive = true
                    publishState()
                    val next = MediaPlayer()
                    player = next
                    next.setAudioAttributes(attributes)
                    next.setDataSource(file.path)
                    next.setOnPreparedListener {
                        if (player === it) {
                            prepared = true
                            if (wanted) requestPlay() else publishState()
                        }
                    }
                    next.setOnCompletionListener { if (player === it) stopSelf() }
                    next.setOnErrorListener { failed, _, _ ->
                        if (player === failed) stopSelf()
                        true
                    }
                    next.prepareAsync()
                } catch (_: Exception) { stopSelf() }
            }
            PLAY -> requestPlay()
            PAUSE -> pausePlayback(true)
            STOP -> stopSelf()
            else -> stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun acquireFocus(): Boolean {
        if (focusGranted) return true
        val outcome = if (Build.VERSION.SDK_INT >= 26) {
            val request = focusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attributes)
                .setOnAudioFocusChangeListener(focusListener)
                .setWillPauseWhenDucked(true)
                .build().also { focusRequest = it }
            audio.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            audio.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        }
        focusGranted = outcome == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        return focusGranted
    }

    private fun abandonFocus() {
        if (Build.VERSION.SDK_INT >= 26) focusRequest?.let { audio.abandonAudioFocusRequest(it) }
        else {
            @Suppress("DEPRECATION")
            audio.abandonAudioFocus(focusListener)
        }
        focusGranted = false
    }

    private fun requestPlay() {
        wanted = true
        if (!prepared) return
        if (acquireFocus()) startPlayback() else { wanted = false; publishState() }
    }

    private fun startPlayback() {
        if (!prepared || !wanted || !focusGranted) return
        try { player?.start(); publishState() } catch (_: Exception) { stopSelf() }
    }

    private fun pausePlayback(user: Boolean) {
        if (user) wanted = false
        try { if (prepared && player?.isPlaying == true) player?.pause() } catch (_: Exception) {}
        if (user) abandonFocus()
        publishState()
    }

    private fun publishState() {
        val playing = prepared && runCatching { player?.isPlaying == true }.getOrDefault(false)
        val position = if (prepared) runCatching { player?.currentPosition?.toLong() ?: 0L }.getOrDefault(0L) else 0L
        val state = if (!prepared) PlaybackState.STATE_BUFFERING else if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
        session.setPlaybackState(PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
                PlaybackState.ACTION_STOP or PlaybackState.ACTION_SEEK_TO)
            .setState(state, position, if (playing) 1f else 0f).build())
        if (prepared) session.setMetadata(android.media.MediaMetadata.Builder()
            .putString(android.media.MediaMetadata.METADATA_KEY_TITLE, "MayaJaal offline audio")
            .putLong(android.media.MediaMetadata.METADATA_KEY_DURATION,
                runCatching { player?.duration?.toLong() ?: 0L }.getOrDefault(0L)).build())
        fun action(name: String, code: Int): PendingIntent = PendingIntent.getService(this, code,
            Intent(this, MayaOfflineAudioService::class.java).setAction(name),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val open = PendingIntent.getActivity(this, NOTICE, MayaSystemTile.openPage(this, "downloads"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        val icon = resources.getIdentifier("ic_stat_onesignal_default", "drawable", packageName)
        val notice = builder.setSmallIcon(if (icon != 0) icon else android.R.drawable.ic_media_play)
            .setContentTitle("MayaJaal offline audio")
            .setContentText(if (!prepared) "Preparing audio" else if (playing) "Playing" else "Paused")
            .setContentIntent(open).setVisibility(Notification.VISIBILITY_PRIVATE)
            .setOnlyAlertOnce(true).setOngoing(playing)
            .addAction(Notification.Action.Builder(if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                if (playing) "Pause" else "Play", action(if (playing) PAUSE else PLAY, 4914)).build())
            .addAction(Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel, "Stop", action(STOP, 4915)).build())
            .setStyle(Notification.MediaStyle().setMediaSession(session.sessionToken).setShowActionsInCompactView(0, 1))
            .build()
        if (Build.VERSION.SDK_INT >= 29)
            startForeground(NOTICE, notice, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        else startForeground(NOTICE, notice)
    }

    private fun releasePlayer() {
        prepared = false
        player?.release()
        player = null
        abandonFocus()
    }

    override fun onDestroy() {
        wanted = false
        releasePlayer()
        session.isActive = false
        session.release()
        @Suppress("DEPRECATION")
        stopForeground(true)
        super.onDestroy()
    }
}
