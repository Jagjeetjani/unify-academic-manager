package com.cupulse.academics.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.net.Uri
import com.cupulse.academics.MainActivity
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.min

/** Shared reader, resolver, and helper utilities for Unify Android AppWidgets. */
object UnifyWidgetData {
    const val PREFS_NAME = "HomeWidgetPreferences"
    const val SNAPSHOT_KEY = "unify_widget_snapshot_v1"
    const val LEGACY_TIMETABLE_KEY = "timetable_data"
    const val ACTION_REFRESH = "com.cupulse.academics.widget.ACTION_REFRESH"
    const val EXTRA_DEEP_LINK = "unify_deep_link"

    private const val HOUR_MS = 3_600_000L
    private const val DAY_MS = 86_400_000L

    data class SlotInfo(
        val subject: String,
        val room: String,
        val startEpochMs: Long,
        val endEpochMs: Long,
        val startLabel: String,
        val endLabel: String,
    )

    data class ScheduleViewState(
        val signedIn: Boolean,
        val isExamMode: Boolean,
        val hasClass: Boolean,
        val badgeText: String,
        val title: String,
        val timeText: String,
        val locationText: String,
        val footerText: String,
        val blockPill: String,
        val slotPill: String,
        val bodyDeepLink: String,
    )

    data class MessViewState(
        val signedIn: Boolean,
        val available: Boolean,
        val isDayScholar: Boolean,
        val pillText: String,
        val shortTitle: String,
        val dishes: String,
        val footerText: String,
    )

    enum class AttendanceTone { SAFE, WARN, CRITICAL, NEUTRAL }

    data class AttendanceViewState(
        val signedIn: Boolean,
        val hasClasses: Boolean,
        val privacyMasked: Boolean,
        val percentValue: Int,
        val centerText: String,
        val statusText: String,
        val footerText: String,
        val tone: AttendanceTone,
    )

    fun saveSnapshot(context: Context, json: String) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putString(SNAPSHOT_KEY, json).apply()
        updateAllWidgets(context)
    }

    fun clearSnapshot(context: Context, signedOutJson: String) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .remove(LEGACY_TIMETABLE_KEY)
            .putString(SNAPSHOT_KEY, signedOutJson)
            .apply()
        updateAllWidgets(context)
    }

    fun updateAllWidgets(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val providers = listOf(
            CuPulseTimetableWidget::class.java,
            UnifyMessWidget::class.java,
            UnifyMessSmallWidget::class.java,
            UnifyAttendanceWidget::class.java,
            UnifyDuoWidget::class.java,
        )
        for (cls in providers) {
            val ids = manager.getAppWidgetIds(ComponentName(context, cls))
            if (ids.isEmpty()) continue
            val intent = Intent(context, cls).apply {
                action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
            }
            context.sendBroadcast(intent)
        }
    }

    fun readSnapshot(context: Context): JSONObject? {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(SNAPSHOT_KEY, null) ?: return null
        return try {
            JSONObject(raw)
        } catch (_: Exception) {
            null
        }
    }

    fun deepLinkPendingIntent(
        context: Context,
        uriString: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse(uriString)
            putExtra(EXTRA_DEEP_LINK, uriString)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun refreshPendingIntent(
        context: Context,
        targetClass: Class<*>,
        widgetId: Int,
    ): PendingIntent {
        val intent = Intent(context, targetClass).apply {
            action = ACTION_REFRESH
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
        }
        return PendingIntent.getBroadcast(
            context,
            9000 + widgetId,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun dateKey(cal: Calendar): String {
        val y = cal.get(Calendar.YEAR)
        val m = cal.get(Calendar.MONTH) + 1
        val d = cal.get(Calendar.DAY_OF_MONTH)
        return String.format(Locale.US, "%04d-%02d-%02d", y, m, d)
    }

    private fun dayKeyShort(cal: Calendar): String =
        SimpleDateFormat("EEE", Locale.ENGLISH).format(cal.time)

    private fun isSameDay(aMs: Long, bMs: Long): Boolean {
        val ca = Calendar.getInstance().apply { timeInMillis = aMs }
        val cb = Calendar.getInstance().apply { timeInMillis = bMs }
        return ca.get(Calendar.YEAR) == cb.get(Calendar.YEAR) &&
            ca.get(Calendar.DAY_OF_YEAR) == cb.get(Calendar.DAY_OF_YEAR)
    }

    private fun parseSlots(arr: JSONArray?, baseDayStartMs: Long? = null): List<SlotInfo> {
        if (arr == null) return emptyList()
        val out = mutableListOf<SlotInfo>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            var startMs = o.optLong("startEpochMs", 0L)
            var endMs = o.optLong("endEpochMs", 0L)
            if ((startMs == 0L || endMs == 0L) && baseDayStartMs != null) {
                val startMin = o.optInt("startMinutes", -1)
                val endMin = o.optInt("endMinutes", -1)
                if (startMin >= 0 && endMin > startMin) {
                    startMs = baseDayStartMs + startMin * 60_000L
                    endMs = baseDayStartMs + endMin * 60_000L
                }
            }
            out.add(
                SlotInfo(
                    subject = o.optString("subject", "").trim(),
                    room = o.optString("room", "").trim(),
                    startEpochMs = startMs,
                    endEpochMs = endMs,
                    startLabel = o.optString("startLabel", "").trim(),
                    endLabel = o.optString("endLabel", "").trim(),
                ),
            )
        }
        return out.sortedBy { it.startEpochMs }
    }

    private fun slotsForCalendar(snap: JSONObject, cal: Calendar): List<SlotInfo> {
        val schedule = snap.optJSONObject("schedule") ?: return emptyList()
        val days = schedule.optJSONObject("days")
        val dk = dateKey(cal)
        if (days != null && days.has(dk)) {
            return parseSlots(days.optJSONArray(dk))
        }
        val weekly = schedule.optJSONObject("weeklyByDay") ?: return emptyList()
        val dayStart = (cal.clone() as Calendar).apply {
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        return parseSlots(weekly.optJSONArray(dayKeyShort(cal)), dayStart)
    }

    fun resolveSchedule(snap: JSONObject?, nowMs: Long = System.currentTimeMillis()): ScheduleViewState {
        if (snap == null || !snap.optBoolean("signedIn", false)) {
            return ScheduleViewState(
                signedIn = false,
                isExamMode = false,
                hasClass = false,
                badgeText = "UNIFY",
                title = "Sign in to Unify",
                timeText = "Sync your timetable & exams",
                locationText = "",
                footerText = "",
                blockPill = "",
                slotPill = "",
                bodyDeepLink = "unify://timetable",
            )
        }

        val examWindowHours = snap.optInt("examWindowHours", 72).coerceAtLeast(1)
        val exams = snap.optJSONArray("exams")
        if (exams != null) {
            for (i in 0 until exams.length()) {
                val e = exams.optJSONObject(i) ?: continue
                val startMs = e.optLong("startEpochMs", 0L)
                val endMs = e.optLong("endEpochMs", startMs + 3 * HOUR_MS)
                if (endMs <= nowMs) continue
                val diffMs = startMs - nowMs
                val sameDay = isSameDay(startMs, nowMs)
                if (diffMs <= examWindowHours * HOUR_MS || sameDay) {
                    val badge = when {
                        sameDay -> "NEXT EXAM · TODAY"
                        isSameDay(startMs, nowMs + DAY_MS) -> "NEXT EXAM · TOMORROW"
                        else -> "NEXT EXAM · ${e.optString("dateLabel", "").uppercase(Locale.ENGLISH)}"
                    }
                    val mode = e.optString("mode", "Offline").ifBlank { "Offline" }
                    val timeLabel = e.optString("timeLabel", "").trim()
                    val block = e.optString("block", "").trim()
                    val slot = e.optString("slot", "").trim()
                    return ScheduleViewState(
                        signedIn = true,
                        isExamMode = true,
                        hasClass = true,
                        badgeText = badge,
                        title = e.optString("subject", "Upcoming Exam").ifBlank { "Upcoming Exam" },
                        timeText = if (timeLabel.isNotEmpty()) "$timeLabel · $mode" else mode,
                        locationText = e.optString("room", "").trim(),
                        footerText = "",
                        blockPill = if (block.isNotEmpty()) "Block $block" else "",
                        slotPill = if (slot.isNotEmpty()) "Slot $slot" else "",
                        bodyDeepLink = "unify://datesheet",
                    )
                }
                break
            }
        }

        val todayCal = Calendar.getInstance().apply { timeInMillis = nowMs }
        val todayDk = dateKey(todayCal)
        val scheduleObj = snap.optJSONObject("schedule")
        val holidayTitle = scheduleObj
            ?.optJSONObject("holidays")
            ?.optString(todayDk, "")
            ?.trim()
            .orEmpty()
        if (holidayTitle.isNotEmpty()) {
            return ScheduleViewState(
                signedIn = true,
                isExamMode = false,
                hasClass = false,
                badgeText = "CAMPUS HOLIDAY",
                title = "Campus Holiday · $holidayTitle",
                timeText = "No regular classes scheduled",
                locationText = "",
                footerText = "Tap to view academic calendar",
                blockPill = "",
                slotPill = "",
                bodyDeepLink = "unify://calendar",
            )
        }
        val workingSatNote = scheduleObj
            ?.optJSONObject("workingSaturdays")
            ?.optString(todayDk, "")
            ?.trim()
            .orEmpty()
        val todaySlots = slotsForCalendar(snap, todayCal)
        val activeIdx = todaySlots.indexOfFirst { it.startEpochMs <= nowMs && it.endEpochMs > nowMs }
        val nextIdx = todaySlots.indexOfFirst { it.startEpochMs > nowMs }

        if (activeIdx >= 0 || nextIdx >= 0) {
            val idx = if (activeIdx >= 0) activeIdx else nextIdx
            val slot = todaySlots[idx]
            val isLive = activeIdx >= 0
            val badge = if (isLive) {
                "NOW · UNTIL ${slot.endLabel}"
            } else {
                "NEXT · ${slot.startLabel}"
            }
            val thenSlot = todaySlots.getOrNull(idx + 1)
            val footer = when {
                thenSlot != null -> "Then ${thenSlot.startLabel} · ${thenSlot.subject}"
                workingSatNote.isNotEmpty() -> workingSatNote
                else -> "Last class of the day"
            }
            return ScheduleViewState(
                signedIn = true,
                isExamMode = false,
                hasClass = true,
                badgeText = badge,
                title = slot.subject.ifBlank { "Class" },
                timeText = if (isLive) "${slot.startLabel} – ${slot.endLabel}" else slot.startLabel,
                locationText = slot.room,
                footerText = footer,
                blockPill = "",
                slotPill = "",
                bodyDeepLink = "unify://timetable",
            )
        }

        val tomorrowCal = (todayCal.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, 1) }
        val tomorrowSlots = slotsForCalendar(snap, tomorrowCal)
        if (tomorrowSlots.isNotEmpty()) {
            val first = tomorrowSlots.first()
            val second = tomorrowSlots.getOrNull(1)
            return ScheduleViewState(
                signedIn = true,
                isExamMode = false,
                hasClass = true,
                badgeText = "TOMORROW · ${first.startLabel}",
                title = first.subject.ifBlank { "Class" },
                timeText = first.startLabel,
                locationText = first.room,
                footerText = if (second != null) {
                    "Then ${second.startLabel} · ${second.subject}"
                } else {
                    "First class tomorrow"
                },
                blockPill = "",
                slotPill = "",
                bodyDeepLink = "unify://timetable",
            )
        }

        return ScheduleViewState(
            signedIn = true,
            isExamMode = false,
            hasClass = false,
            badgeText = "SCHEDULE",
            title = "No classes scheduled",
            timeText = "Enjoy your day off",
            locationText = "",
            footerText = "Tap to view full timetable",
            blockPill = "",
            slotPill = "",
            bodyDeepLink = "unify://timetable",
        )
    }

    fun resolveMess(snap: JSONObject?, nowMs: Long = System.currentTimeMillis()): MessViewState {
        if (snap == null || !snap.optBoolean("signedIn", false)) {
            return MessViewState(
                signedIn = false,
                available = false,
                isDayScholar = false,
                pillText = "MESS",
                shortTitle = "Sign in to Unify",
                dishes = "View today's hostel mess menu & quick QR",
                footerText = "",
            )
        }
        val mess = snap.optJSONObject("mess")
        val isDayScholar = mess?.optBoolean("isDayScholar", false) ?: snap.optBoolean("isDayScholar", false)
        if (isDayScholar) {
            return MessViewState(
                signedIn = true,
                available = false,
                isDayScholar = true,
                pillText = "DAY SCHOLAR",
                shortTitle = "Hostel Mess",
                dishes = "Day Scholar mode is active in Unify.",
                footerText = "Tap to view weekly menu",
            )
        }
        val days = mess?.optJSONObject("days")
        if (mess == null || !mess.optBoolean("available", false) || days == null) {
            return MessViewState(
                signedIn = true,
                available = false,
                isDayScholar = false,
                pillText = "MESS TODAY",
                shortTitle = "Menu unavailable",
                dishes = "Open Unify to refresh the weekly mess menu.",
                footerText = "Hostel Mess · Today",
            )
        }

        val todayCal = Calendar.getInstance().apply { timeInMillis = nowMs }
        val todayMeals = days.optJSONArray(dateKey(todayCal))
        if (todayMeals != null) {
            for (i in 0 until todayMeals.length()) {
                val m = todayMeals.optJSONObject(i) ?: continue
                val startMs = m.optLong("startEpochMs", 0L)
                val endMs = m.optLong("endEpochMs", 0L)
                if (endMs <= nowMs) continue
                val isLive = startMs <= nowMs && endMs > nowMs
                val name = m.optString("name", "Meal")
                val startLabel = m.optString("startLabel", "")
                val windowLabel = m.optString("windowLabel", startLabel)
                val pill = if (isLive) {
                    "${name.uppercase(Locale.ENGLISH)} · $windowLabel"
                } else {
                    "${name.uppercase(Locale.ENGLISH)} · $startLabel"
                }
                val nextMeal = todayMeals.optJSONObject(i + 1)
                val footer = if (nextMeal != null) {
                    "Next: ${nextMeal.optString("name", "")} · ${nextMeal.optString("startLabel", "")}"
                } else {
                    "Hostel Mess · Today"
                }
                return MessViewState(
                    signedIn = true,
                    available = true,
                    isDayScholar = false,
                    pillText = pill,
                    shortTitle = "$name · $startLabel",
                    dishes = m.optString("dishes", ""),
                    footerText = footer,
                )
            }
        }

        val tomorrowCal = (todayCal.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, 1) }
        val tomorrowMeals = days.optJSONArray(dateKey(tomorrowCal))
        if (tomorrowMeals != null && tomorrowMeals.length() > 0) {
            val first = tomorrowMeals.optJSONObject(0)
            if (first != null) {
                val name = first.optString("name", "Breakfast")
                val startLabel = first.optString("startLabel", "")
                return MessViewState(
                    signedIn = true,
                    available = true,
                    isDayScholar = false,
                    pillText = "TOMORROW · ${name.uppercase(Locale.ENGLISH)}",
                    shortTitle = "$name · $startLabel",
                    dishes = first.optString("dishes", ""),
                    footerText = "Starts tomorrow at $startLabel",
                )
            }
        }

        return MessViewState(
            signedIn = true,
            available = false,
            isDayScholar = false,
            pillText = "MESS TODAY",
            shortTitle = "Menu unavailable",
            dishes = "Open Unify to refresh the weekly mess menu.",
            footerText = "Hostel Mess · Today",
        )
    }

    fun resolveAttendance(snap: JSONObject?): AttendanceViewState {
        if (snap == null || !snap.optBoolean("signedIn", false)) {
            return AttendanceViewState(
                signedIn = false,
                hasClasses = false,
                privacyMasked = false,
                percentValue = 0,
                centerText = "—",
                statusText = "Sign in",
                footerText = "Open Unify",
                tone = AttendanceTone.NEUTRAL,
            )
        }
        val att = snap.optJSONObject("attendance")
        val goal = att?.optInt("goalPercent", 75) ?: snap.optInt("goalPercent", 75)
        val hasClasses = att?.optBoolean("hasClasses", false) ?: false
        val masked = att?.optBoolean("privacyMasked", false) ?: false
        if (!hasClasses) {
            return AttendanceViewState(
                signedIn = true,
                hasClasses = false,
                privacyMasked = false,
                percentValue = 0,
                centerText = "0%",
                statusText = "No classes yet",
                footerText = "Goal $goal%",
                tone = AttendanceTone.NEUTRAL,
            )
        }
        if (masked) {
            return AttendanceViewState(
                signedIn = true,
                hasClasses = true,
                privacyMasked = true,
                percentValue = 0,
                centerText = "••%",
                statusText = "Protected",
                footerText = "Protected · Goal $goal%",
                tone = AttendanceTone.NEUTRAL,
            )
        }
        val rounded = att?.optInt("overallRounded", 0) ?: 0
        val safeCount = att?.optInt("safeCount", 0) ?: 0
        val shortCount = att?.optInt("shortCount", 0) ?: 0
        val total = safeCount + shortCount
        val tone = when {
            shortCount == 0 && rounded >= goal -> AttendanceTone.SAFE
            shortCount == 1 || rounded >= goal - 5 -> AttendanceTone.WARN
            else -> AttendanceTone.CRITICAL
        }
        val statusText = if (shortCount == 0) "All Safe" else "$shortCount Short"
        val footerText = if (total > 0) {
            "$safeCount/$total safe · Goal $goal%"
        } else {
            "Goal $goal%"
        }
        return AttendanceViewState(
            signedIn = true,
            hasClasses = true,
            privacyMasked = false,
            percentValue = rounded.coerceIn(0, 100),
            centerText = "$rounded%",
            statusText = statusText,
            footerText = footerText,
            tone = tone,
        )
    }

    fun isDarkTheme(context: Context): Boolean =
        (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES

    /** Renders a crisp anti-aliased circular arc gauge bitmap for Attendance Health. */
    fun renderAttendanceRing(
        context: Context,
        state: AttendanceViewState,
        sizePx: Int = 220,
    ): Bitmap {
        val isDark = isDarkTheme(context)
        val bitmap = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val stroke = sizePx * 0.11f
        val pad = stroke / 2f + 6f
        val rect = RectF(pad, pad, sizePx - pad, sizePx - pad)

        val trackColor = if (isDark) 0xFF2C2C2E.toInt() else 0xFFE5E5EA.toInt()
        val arcColor = when (state.tone) {
            AttendanceTone.SAFE -> if (isDark) 0xFF30D158.toInt() else 0xFF34C759.toInt()
            AttendanceTone.WARN -> if (isDark) 0xFFFF9F0A.toInt() else 0xFFF59E0B.toInt()
            AttendanceTone.CRITICAL -> if (isDark) 0xFFFF453A.toInt() else 0xFFFF3B30.toInt()
            AttendanceTone.NEUTRAL -> if (isDark) 0xFF48484A.toInt() else 0xFFC7C7CC.toInt()
        }
        val textColor = if (isDark) 0xFFFFFFFF.toInt() else 0xFF0F172A.toInt()

        val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            color = trackColor
            strokeCap = Paint.Cap.ROUND
        }
        canvas.drawArc(rect, 0f, 360f, false, trackPaint)

        val progress = if (state.hasClasses && !state.privacyMasked && state.signedIn) {
            state.percentValue.coerceIn(0, 100) / 100f
        } else {
            0f
        }
        if (progress > 0f) {
            val arcPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = stroke
                color = arcColor
                strokeCap = Paint.Cap.ROUND
            }
            canvas.drawArc(rect, -90f, 360f * progress, false, arcPaint)
        }

        val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = textColor
            textAlign = Paint.Align.CENTER
            textSize = min(sizePx * 0.25f, 58f)
            isFakeBoldText = true
        }
        val y = sizePx / 2f - (textPaint.descent() + textPaint.ascent()) / 2f
        canvas.drawText(state.centerText, sizePx / 2f, y, textPaint)
        return bitmap
    }

    fun formatTimestampHint(): String =
        SimpleDateFormat("h:mm a", Locale.ENGLISH).format(Date())
}
