package com.mayajaal.online

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/** Opens ordinary authenticated UI; never changes sensitive device settings. */
class MayaSystemTile : TileService() {
    companion object {
        fun openPage(context: Context, page: String): Intent =
            Intent(context, MainActivity::class.java)
                .setAction("com.mayajaal.online.OPEN_SYSTEM_PAGE")
                .putExtra("maya_system_page", page)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
    }
    override fun onStartListening() {
        super.onStartListening()
        qsTile?.apply {
            state = Tile.STATE_ACTIVE
            label = "MayaJaal"
            updateTile()
        }
    }
    override fun onClick() {
        super.onClick()
        unlockAndRun {
            val intent = openPage(this, "system")
            if (Build.VERSION.SDK_INT >= 34) {
                startActivityAndCollapse(PendingIntent.getActivity(this, 4910, intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            } else {
                @Suppress("DEPRECATION")
                startActivityAndCollapse(intent)
            }
        }
    }
}
