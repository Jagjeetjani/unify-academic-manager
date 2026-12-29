package com.cupulse.academics.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import com.cupulse.academics.R

/** 4×2 Mess Menu + Quick QR Home Screen Widget. */
class UnifyMessWidget : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val snap = UnifyWidgetData.readSnapshot(context)
        val state = UnifyWidgetData.resolveMess(snap)

        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_mess_medium)
            views.setTextViewText(R.id.mess_pill, state.pillText)
            views.setTextViewText(R.id.mess_dishes, state.dishes.ifBlank { state.shortTitle })
            if (state.footerText.isNotEmpty()) {
                views.setViewVisibility(R.id.mess_footer, View.VISIBLE)
                views.setTextViewText(R.id.mess_footer, state.footerText)
            } else {
                views.setViewVisibility(R.id.mess_footer, View.GONE)
            }

            views.setOnClickPendingIntent(
                R.id.mess_menu_area,
                UnifyWidgetData.deepLinkPendingIntent(
                    context,
                    "unify://mess-menu",
                    widgetId + 300,
                ),
            )
            views.setOnClickPendingIntent(
                R.id.mess_qr_area,
                UnifyWidgetData.deepLinkPendingIntent(
                    context,
                    "unify://mess-qr",
                    widgetId + 400,
                ),
            )
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
