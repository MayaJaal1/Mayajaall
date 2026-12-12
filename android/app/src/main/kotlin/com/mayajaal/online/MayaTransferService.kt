package com.mayajaal.online

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder

/**
 * Keeps an explicitly started, active download's Flutter process foreground
 * while its existing transfer runs. It does not restart or resume transfers
 * after process death, reboot, force-stop, or Android service timeout.
 */
class MayaTransferService : Service() {
    companion object {
        const val CHANNEL = "maya_transfers_v1"
        const val NOTICE = 4912
        const val UPDATE = "com.mayajaal.online.UPDATE_TRANSFER"
        var active: MayaTransferService? = null
            private set
    }
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        active = this
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(CHANNEL, "Active downloads", NotificationManager.IMPORTANCE_LOW)
            channel.description = "Progress of active, user-started downloads"
            channel.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action != UPDATE) {
            stopSelf()
            return START_NOT_STICKY
        }
        updateProgress(intent.getIntExtra("count", 0), intent.getIntExtra("progress", -1))
        return START_NOT_STICKY
    }

    fun updateProgress(rawCount: Int, rawProgress: Int) {
        val count = rawCount.coerceIn(0, 999)
        if (count == 0) { stopSelf(); return }
        val progress = rawProgress.coerceIn(-1, 100)
        val open = PendingIntent.getActivity(this, NOTICE, MayaSystemTile.openPage(this, "downloads"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL)
            else Notification.Builder(this)
        val icon = resources.getIdentifier("ic_stat_onesignal_default", "drawable", packageName)
        val notification = builder.setSmallIcon(if (icon != 0) icon else android.R.drawable.stat_sys_download)
            .setContentTitle(if (count == 1) "MayaJaal download" else "MayaJaal downloads ($count)")
            .setContentText(if (progress >= 0) "$progress% complete" else "Transfer in progress")
            .setProgress(100, progress.coerceAtLeast(0), progress < 0)
            .setOngoing(true).setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(open).build()
        try {
            if (Build.VERSION.SDK_INT >= 29)
                startForeground(NOTICE, notification, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            else startForeground(NOTICE, notification)
        } catch (_: Exception) { stopSelf() }
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf()
    }

    override fun onDestroy() {
        if (active === this) active = null
        stopForeground(true)
        super.onDestroy()
    }
}
