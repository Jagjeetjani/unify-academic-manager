package com.cupulse.academics.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import com.cupulse.academics.MainActivity
import com.cupulse.academics.R
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class CuPulseTimetableWidget : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val raw = widgetData.getString("timetable_data", "{}") ?: "{}"
        val dayKey = SimpleDateFormat("EEE", Locale.ENGLISH).format(Date())
        val dayFull = SimpleDateFormat("EEEE", Locale.ENGLISH).format(Date())
        val count = try {
            JSONObject(raw).optJSONArray(dayKey)?.length() ?: 0
        } catch (_: Exception) {
            0
        }

        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_timetable)
            views.setTextViewText(R.id.widget_day, "CU Pulse • $dayFull")
            views.setTextViewText(
                R.id.widget_count,
                if (count == 1) "1 class" else "$count classes",
            )
            val serviceIntent = Intent(context, TimetableWidgetService::class.java).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
            }
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                widgetId,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
            views.setOnClickPendingIntent(R.id.widget_empty, pendingIntent)
            views.setPendingIntentTemplate(R.id.widget_list, pendingIntent)

            @Suppress("DEPRECATION")
            views.setRemoteAdapter(R.id.widget_list, serviceIntent)
            views.setEmptyView(R.id.widget_list, R.id.widget_empty)
            appWidgetManager.updateAppWidget(widgetId, views)
            appWidgetManager.notifyAppWidgetViewDataChanged(widgetId, R.id.widget_list)
        }
    }
}

class TimetableWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        TimetableRemoteViewsFactory(applicationContext)
}

class TimetableRemoteViewsFactory(
    private val context: Context,
) : RemoteViewsService.RemoteViewsFactory {

    private data class Slot(
        val subjectName: String,
        val time: String,
        val room: String,
        val teacher: String,
        val sessionType: String,
    )

    private val items = mutableListOf<Slot>()

    override fun onCreate() {}

    override fun onDataSetChanged() {
        items.clear()
        val prefs = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        val raw = prefs.getString("timetable_data", "{}") ?: "{}"
        val dayKey = SimpleDateFormat("EEE", Locale.ENGLISH).format(Date())
        try {
            val arr = JSONObject(raw).optJSONArray(dayKey) ?: return
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                items.add(
                    Slot(
                        subjectName = obj.optString("subjectName", ""),
                        time = obj.optString("time", ""),
                        room = obj.optString("room", ""),
                        teacher = obj.optString("teacher", ""),
                        sessionType = obj.optString("sessionType", "L"),
                    ),
                )
            }
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() = items.clear()
    override fun getCount(): Int = items.size

    override fun getViewAt(position: Int): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_timetable_item)
        if (position !in items.indices) return views
        val s = items[position]
        val typeLabel = when (s.sessionType.uppercase(Locale.ENGLISH)) {
            "P" -> "PRACTICAL"
            "T" -> "TUTORIAL"
            else -> "LECTURE"
        }
        views.setTextViewText(R.id.item_time, s.time)
        views.setTextViewText(R.id.item_type, typeLabel)
        views.setTextViewText(R.id.item_subject, s.subjectName)
        views.setTextViewText(
            R.id.item_meta,
            listOf(s.room, s.teacher).filter { it.isNotBlank() }.joinToString(" • "),
        )
        views.setOnClickFillInIntent(R.id.item_root, Intent())
        return views
    }

    override fun getLoadingView(): RemoteViews? = null
    override fun getViewTypeCount(): Int = 1
    override fun getItemId(position: Int): Long = position.toLong()
    override fun hasStableIds(): Boolean = true
}
