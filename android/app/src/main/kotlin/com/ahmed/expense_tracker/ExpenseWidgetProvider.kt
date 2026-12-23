package com.ahmed.expense_tracker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

// ويدجتات صغيرة منفصلة زي «عاداتي»: كل واحدة لغرض واحد وحجم صغير،
// بدل الويدجت الكبيرة اللي كانت حاشرة كل الأرقام في مكان واحد.

fun openAppIntent(context: Context, action: String? = null): PendingIntent {
    val intent = Intent(context, MainActivity::class.java).apply {
        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        if (action != null) putExtra("widget_action", action)
    }
    return PendingIntent.getActivity(
        context, action.hashCode(), intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )
}

private fun isFresh(data: SharedPreferences): Boolean {
    val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
    return data.getString("expense_date", null) == today
}

/// ١) مصروف النهاردة بس (2x2). نفس اسم المزوّد القديم عشان الويدجت
/// المحطوطة على الشاشة تتحول للصغيرة بدل ما تختفي.
class ExpenseWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray, data: SharedPreferences) {
        for (id in ids) {
            val v = RemoteViews(context.packageName, R.layout.widget_today)
            if (isFresh(data)) {
                v.setTextViewText(R.id.w_today_amount, data.getString("w_today_amount", "0 جنيه"))
                v.setTextViewText(R.id.w_list_name, data.getString("w_list_name", ""))
            } else {
                v.setTextViewText(R.id.w_today_amount, "يوم جديد 🌅")
                v.setTextViewText(R.id.w_list_name, "افتح التطبيق")
            }
            v.setOnClickPendingIntent(R.id.widget_root, openAppIntent(context))
            mgr.updateAppWidget(id, v)
        }
    }
}

/// ٢) فاضل من الميزانية بس (2x2) مع شريط تقدم.
class BudgetLeftWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray, data: SharedPreferences) {
        for (id in ids) {
            val v = RemoteViews(context.packageName, R.layout.widget_budget)
            if (isFresh(data)) {
                v.setTextViewText(R.id.w_budget_amount, data.getString("w_budget_left", "—"))
                v.setTextViewText(R.id.w_budget_sub, data.getString("w_budget_label", ""))
                v.setProgressBar(R.id.w_budget_bar, 100, data.getInt("w_budget_pct", 0), false)
            } else {
                v.setTextViewText(R.id.w_budget_amount, "يوم جديد 🌅")
                v.setTextViewText(R.id.w_budget_sub, "افتح التطبيق")
                v.setProgressBar(R.id.w_budget_bar, 100, 0, false)
            }
            v.setOnClickPendingIntent(R.id.widget_root, openAppIntent(context))
            mgr.updateAppWidget(id, v)
        }
    }
}

/// ٣) مصروف الشهر وأكبر تصنيف بس (2x2).
class MonthTopWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray, data: SharedPreferences) {
        for (id in ids) {
            val v = RemoteViews(context.packageName, R.layout.widget_month)
            if (isFresh(data)) {
                v.setTextViewText(R.id.w_month_amount, data.getString("w_month_amount", "0 جنيه"))
                v.setTextViewText(R.id.w_month_sub, data.getString("w_top_category", ""))
            } else {
                v.setTextViewText(R.id.w_month_amount, "يوم جديد 🌅")
                v.setTextViewText(R.id.w_month_sub, "افتح التطبيق")
            }
            v.setOnClickPendingIntent(R.id.widget_root, openAppIntent(context))
            mgr.updateAppWidget(id, v)
        }
    }
}

/// ٤) زر تسجيل صوتي سريع بس (2x1): يفتح التطبيق على التسجيل مباشرة.
class VoiceQuickWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray, data: SharedPreferences) {
        for (id in ids) {
            val v = RemoteViews(context.packageName, R.layout.widget_voice)
            v.setOnClickPendingIntent(R.id.widget_root, openAppIntent(context, "voice"))
            mgr.updateAppWidget(id, v)
        }
    }
}
