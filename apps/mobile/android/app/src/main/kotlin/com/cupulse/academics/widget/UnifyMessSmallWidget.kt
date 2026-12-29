package com.cupulse.academics.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews
import com.cupulse.academics.R

/** 2×2 Compact Mess Today Home Screen Widget opening Mess QR Pass directly. */
class UnifyMessSmallWidget : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val snap = UnifyWidgetData.readSnapshot(context)
        val state = UnifyWidgetData.resolveMess(snap)

        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_mess_small)
            views.setTextViewText(R.id.mess_small_title, state.shortTitle)
            views.setTextViewText(R.id.mess_small_dishes, state.dishes)
            views.setOnClickPendingIntent(
                R.id.mess_small_root,
                UnifyWidgetData.deepLinkPendingIntent(
                    context,
                    "unify://mess-qr",
                    widgetId + 500,
                ),
            )
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
