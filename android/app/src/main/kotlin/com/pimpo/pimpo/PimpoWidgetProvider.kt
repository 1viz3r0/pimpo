package com.pimpo.pimpo

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class PimpoWidgetProvider : AppWidgetProvider() {
    companion object {
        const val ACTION_WIDGET_UPDATE = "com.pimpo.pimpo.widget.UPDATE"
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (appWidgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onReceive(context: Context, intent: Intent?) {
        super.onReceive(context, intent)
        if (intent?.action == ACTION_WIDGET_UPDATE) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, PimpoWidgetProvider::class.java))
            for (id in ids) updateWidget(context, manager, id)
        }
    }

    private fun updateWidget(context: Context, manager: AppWidgetManager, appWidgetId: Int) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val title = prefs.getString("flutter.pimpo_w_title", null)?.takeIf { it.isNotBlank() } ?: "Pimpo"
        val subtitle = prefs.getString("flutter.pimpo_w_sub", null)?.takeIf { it.isNotBlank() } ?: "Tap to open Pimpo"
        val status = prefs.getString("flutter.pimpo_w_status", null).orEmpty()

        val views = RemoteViews(context.packageName, R.layout.pimpo_widget)
        views.setTextViewText(R.id.widget_title, title)
        views.setTextViewText(R.id.widget_sub, subtitle)
        views.setTextViewText(R.id.widget_status, status)
        views.setViewVisibility(R.id.widget_status, if (status.isBlank()) android.view.View.GONE else android.view.View.VISIBLE)

        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        val pending = PendingIntent.getActivity(context, 0, openIntent, flags)
        views.setOnClickPendingIntent(R.id.widget_root, pending)
        manager.updateAppWidget(appWidgetId, views)
    }
}
