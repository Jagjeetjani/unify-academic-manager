package com.cupulse.academics.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import com.cupulse.academics.R

/** Compact 2×2 Duo Mode Home Screen Widget reading from shared offline snapshot. */
class UnifyDuoWidget : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val snap = UnifyWidgetData.readSnapshot(context)
        val duo = snap?.optJSONObject("duo")
        val isPaired = duo?.optBoolean("isPaired", false) == true
        val partnerName = duo?.optString("partnerName", "")?.trim().orEmpty()
            .ifEmpty { "Duo Mode" }
        val statusLine = if (isPaired) {
            duo?.optString("statusLine", "Paired")?.trim().orEmpty().ifEmpty { "Paired" }
        } else {
            "Pair with a friend in Unify"
        }
        val nextFree = if (isPaired) {
            duo?.optString("nextFreeLine", "")?.trim().orEmpty()
        } else {
            ""
        }
        val pingText = if (isPaired && duo?.isNull("pingText") == false) {
            duo.optString("pingText", "").trim()
        } else {
            ""
        }
        val isFree = duo?.optBoolean("isFreeNow", false) == true

        val pillBg = when {
            !isPaired -> R.drawable.widget_pill_neutral
            isFree -> R.drawable.widget_pill_green
            else -> R.drawable.widget_pill_blue
        }
        val pillColor = ContextCompat.getColor(
            context,
            when {
                !isPaired -> R.color.widget_text_secondary
                isFree -> R.color.widget_green_text
                else -> R.color.widget_blue_text
            },
        )

        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_duo)
            views.setTextViewText(R.id.duo_badge, if (isPaired) partnerName else "DUO MODE")
            views.setInt(R.id.duo_badge, "setBackgroundResource", pillBg)
            views.setTextColor(R.id.duo_badge, pillColor)
            views.setTextViewText(R.id.duo_status, statusLine)
            if (nextFree.isNotEmpty()) {
                views.setTextViewText(R.id.duo_subline, nextFree)
                views.setViewVisibility(R.id.duo_subline, View.VISIBLE)
            } else {
                views.setViewVisibility(R.id.duo_subline, View.GONE)
            }
            if (pingText.isNotEmpty()) {
                views.setTextViewText(R.id.duo_footer, pingText)
                views.setViewVisibility(R.id.duo_footer, View.VISIBLE)
            } else if (!isPaired) {
                views.setTextViewText(R.id.duo_footer, "Open Duo ›")
                views.setViewVisibility(R.id.duo_footer, View.VISIBLE)
            } else {
                views.setViewVisibility(R.id.duo_footer, View.GONE)
            }
            views.setOnClickPendingIntent(
                R.id.duo_root,
                UnifyWidgetData.deepLinkPendingIntent(
                    context,
                    "unify://duo",
                    widgetId + 800,
                ),
            )
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
