package com.cupulse.academics.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import com.cupulse.academics.R

/** 2×2 Attendance Health Home Screen Widget with Canvas-rendered circular arc gauge. */
class UnifyAttendanceWidget : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val snap = UnifyWidgetData.readSnapshot(context)
        val state = UnifyWidgetData.resolveAttendance(snap)
        val ring = UnifyWidgetData.renderAttendanceRing(context, state)

        val (statusBg, statusColor) = when (state.tone) {
            UnifyWidgetData.AttendanceTone.SAFE ->
                R.drawable.widget_pill_green to ContextCompat.getColor(context, R.color.widget_green_text)
            UnifyWidgetData.AttendanceTone.WARN ->
                R.drawable.widget_pill_amber to ContextCompat.getColor(context, R.color.widget_amber_text)
            UnifyWidgetData.AttendanceTone.CRITICAL ->
                R.drawable.widget_pill_red to ContextCompat.getColor(context, R.color.widget_red_text)
            UnifyWidgetData.AttendanceTone.NEUTRAL ->
                R.drawable.widget_pill_neutral to ContextCompat.getColor(context, R.color.widget_text_secondary)
        }

        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_attendance_small)
            views.setImageViewBitmap(R.id.att_ring_img, ring)
            views.setTextViewText(R.id.att_status_pill, state.statusText)
            views.setInt(R.id.att_status_pill, "setBackgroundResource", statusBg)
            views.setTextColor(R.id.att_status_pill, statusColor)
            views.setTextViewText(R.id.att_footer, state.footerText)
            views.setOnClickPendingIntent(
                R.id.att_root,
                UnifyWidgetData.deepLinkPendingIntent(
                    context,
                    "unify://attendance",
                    widgetId + 600,
                ),
            )
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
