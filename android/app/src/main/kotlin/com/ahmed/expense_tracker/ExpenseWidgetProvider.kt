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

class ExpenseWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val fresh = widgetData.getString("expense_date", null) == today
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.expense_widget)
            if (fresh) {
                views.setTextViewText(
                    R.id.widget_today,
                    widgetData.getString("expense_today", "النهاردة: 0 جنيه")
                )
                views.setTextViewText(
                    R.id.widget_month,
                    widgetData.getString("expense_month", "الشهر: 0 جنيه")
                )
                views.setTextViewText(
                    R.id.widget_budget,
                    widgetData.getString("expense_budget", "")
                )
            } else {
                // Never present yesterday's numbers as today's.
                views.setTextViewText(R.id.widget_today, "يوم جديد 🌅")
                views.setTextViewText(R.id.widget_month, "افتح التطبيق لتحديث الأرقام")
                views.setTextViewText(R.id.widget_budget, "")
            }
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pending = PendingIntent.getActivity(
                context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, pending)
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
