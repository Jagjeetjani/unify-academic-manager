package com.cupulse.academics.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import com.cupulse.academics.R

/**
 * Smart Schedule 4×2 Home Screen Widget (preserving class name `CuPulseTimetableWidget`
 * for backward compatibility with existing pinned widgets).
 * Automatically switches between Normal Class Mode and Exam Week Mode (<= 72h).
 */
class CuPulseTimetableWidget : AppWidgetProvider() {

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == UnifyWidgetData.ACTION_REFRESH) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, CuPulseTimetableWidget::class.java),
            )
            onUpdate(context, manager, ids)
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val snap = UnifyWidgetData.readSnapshot(context)
        val state = UnifyWidgetData.resolveSchedule(snap)

        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_timetable)
            views.setOnClickPendingIntent(
                R.id.sched_root,
                UnifyWidgetData.deepLinkPendingIntent(
                    context,
                    state.bodyDeepLink,
                    widgetId + 100,
                ),
            )
            views.setOnClickPendingIntent(
                R.id.sched_refresh,
                UnifyWidgetData.refreshPendingIntent(
                    context,
                    CuPulseTimetableWidget::class.java,
                    widgetId,
                ),
            )

            views.setTextViewText(R.id.sched_badge, state.badgeText)
            views.setTextViewText(R.id.sched_title, state.title)
            views.setTextViewText(R.id.sched_time, state.timeText)

            if (state.isExamMode) {
                views.setInt(
                    R.id.sched_accent_bar,
                    "setBackgroundResource",
                    R.drawable.widget_accent_amber,
                )
                views.setInt(
                    R.id.sched_badge,
                    "setBackgroundResource",
                    R.drawable.widget_pill_amber,
                )
                views.setTextColor(
                    R.id.sched_badge,
                    ContextCompat.getColor(context, R.color.widget_amber_text),
                )
                views.setViewVisibility(R.id.sched_location_row, View.GONE)
                views.setViewVisibility(R.id.sched_footer_normal, View.GONE)
                views.setViewVisibility(R.id.sched_footer_exam, View.VISIBLE)

                if (state.blockPill.isNotEmpty()) {
                    views.setViewVisibility(R.id.sched_block_pill, View.VISIBLE)
                    views.setTextViewText(R.id.sched_block_pill, state.blockPill)
                } else {
                    views.setViewVisibility(R.id.sched_block_pill, View.GONE)
                }
                if (state.slotPill.isNotEmpty()) {
                    views.setViewVisibility(R.id.sched_slot_pill, View.VISIBLE)
                    views.setTextViewText(R.id.sched_slot_pill, state.slotPill)
                } else {
                    views.setViewVisibility(R.id.sched_slot_pill, View.GONE)
                }
                views.setOnClickPendingIntent(
                    R.id.sched_id_pass_btn,
                    UnifyWidgetData.deepLinkPendingIntent(
                        context,
                        "unify://digital-id",
                        widgetId + 200,
                    ),
                )
            } else {
                views.setInt(
                    R.id.sched_accent_bar,
                    "setBackgroundResource",
                    R.drawable.widget_accent_blue,
                )
                views.setInt(
                    R.id.sched_badge,
                    "setBackgroundResource",
                    R.drawable.widget_pill_blue,
                )
                views.setTextColor(
                    R.id.sched_badge,
                    ContextCompat.getColor(context, R.color.widget_blue_text),
                )
                views.setViewVisibility(R.id.sched_footer_exam, View.GONE)

                if (state.locationText.isNotEmpty()) {
                    views.setViewVisibility(R.id.sched_location_row, View.VISIBLE)
                    views.setTextViewText(R.id.sched_location, state.locationText)
                } else {
                    views.setViewVisibility(R.id.sched_location_row, View.GONE)
                }
                if (state.footerText.isNotEmpty()) {
                    views.setViewVisibility(R.id.sched_footer_normal, View.VISIBLE)
                    views.setTextViewText(R.id.sched_footer_normal, state.footerText)
                } else {
                    views.setViewVisibility(R.id.sched_footer_normal, View.GONE)
                }
            }

            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
