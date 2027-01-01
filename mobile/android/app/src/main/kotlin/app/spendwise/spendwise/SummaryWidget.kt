package app.spendwise.spendwise

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class SummaryWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        refresh(context)
    }

    companion object {
        // No plaintext totals on disk. After process death, opening Spendwise
        // repopulates the widget from the encrypted ledger.
        private var snapshot: Map<*, *> = emptyMap<String, Any>()

        fun publish(context: Context, data: Map<*, *>) {
            snapshot = data
            refresh(context)
        }

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, SummaryWidget::class.java))
            if (ids.isEmpty()) return
            val privacy = context.getSharedPreferences("privacy", Context.MODE_PRIVATE)
            val enabled = context.getSharedPreferences("display", Context.MODE_PRIVATE)
                .getStringSet("options", null)?.contains("widgetAmounts") == true
            val expired = ((snapshot["expires"] as? Long) ?: 0L) <= System.currentTimeMillis()
            val visible = enabled && !expired && !privacy.getBoolean("lock", false) &&
                !privacy.getBoolean("screens", false) && snapshot["income"] is String &&
                snapshot["expense"] is String
            val masked = context.getString(R.string.summary_mask)
            val views = RemoteViews(context.packageName, R.layout.summary_widget)
            val launch = Intent.makeMainActivity(ComponentName(context, MainActivity::class.java))
            views.setOnClickPendingIntent(R.id.summary_root,
                PendingIntent.getActivity(context, 0, launch, PendingIntent.FLAG_IMMUTABLE))
            views.setInt(R.id.summary_background, "setColorFilter",
                (snapshot["accent"] as? Number)?.toInt() ?: 0xff37318d.toInt())
            views.setTextViewText(R.id.summary_month, if (expired) context.getString(R.string.summary_refresh)
                else snapshot["month"] as? String)
            views.setTextViewText(R.id.summary_income, if (visible) snapshot["income"] as String else masked)
            views.setTextViewText(R.id.summary_expense, if (visible) snapshot["expense"] as String else masked)
            manager.updateAppWidget(ids, views)
        }
    }
}
