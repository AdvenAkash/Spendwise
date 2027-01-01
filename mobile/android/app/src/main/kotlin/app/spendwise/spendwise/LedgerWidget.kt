package app.spendwise.spendwise

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

// The launcher never receives a balance, account name or database key.
class LedgerWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val launch = Intent.makeMainActivity(android.content.ComponentName(context, MainActivity::class.java))
        val action = PendingIntent.getActivity(context, 0, launch, PendingIntent.FLAG_IMMUTABLE)
        val views = RemoteViews(context.packageName, R.layout.ledger_widget)
        views.setOnClickPendingIntent(R.id.open_ledger, action)
        manager.updateAppWidget(ids, views)
    }
}
