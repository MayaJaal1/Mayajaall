package com.mayajaal.online

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews

/** No account data is stored or exposed on the launcher. */
class MayaQuickWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.maya_quick_widget)
            fun action(view: Int, page: String, offset: Int) {
                views.setOnClickPendingIntent(view, PendingIntent.getActivity(
                    context, id * 4 + offset, MayaSystemTile.openPage(context, page),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            }
            action(R.id.maya_widget_title, "system", 0)
            action(R.id.maya_widget_downloads, "downloads", 1)
            action(R.id.maya_widget_notices, "notifications", 2)
            manager.updateAppWidget(id, views)
        }
    }
}
