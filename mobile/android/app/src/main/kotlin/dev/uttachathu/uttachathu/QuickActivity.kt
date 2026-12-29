package dev.uttachathu.uttachathu

import android.app.PendingIntent
import android.app.StatusBarManager
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import android.widget.RemoteViews

/**
 * The scanner as a small panel over whatever is on screen. The tile, the home screen button and
 * holding the power button open this. The launcher icon opens [MainActivity] instead.
 */
class QuickActivity : MainActivity() {
    override fun getDartEntrypointArgs() = listOf("quick")

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 31) {
            // Softens the app behind. Phones that cannot do this show it dimmed only.
            window.addFlags(WindowManager.LayoutParams.FLAG_BLUR_BEHIND)
            window.attributes = window.attributes.apply { blurBehindRadius = 24 }
        }
    }

    @Suppress("DEPRECATION")
    override fun finish() {
        super.finish()
        overridePendingTransition(0, android.R.anim.fade_out)
    }

    companion object {
        fun intent(context: Context): Intent = Intent(context, QuickActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

        fun pending(context: Context): PendingIntent = PendingIntent.getActivity(
            context, 0, intent(context), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }
}

/** A button on the home screen that opens the panel. */
class ScanWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val views = RemoteViews(context.packageName, R.layout.scan_widget)
        views.setOnClickPendingIntent(R.id.scan_widget, QuickActivity.pending(context))
        ids.forEach { manager.updateAppWidget(it, views) }
    }
}

/** Ways to open the panel. Each returns false when this phone cannot start it from here. */
object QuickAccess {
    /** Only the shopper can choose the assistant app, so this opens Android's own setting. */
    fun openAssistantSettings(context: Context): Boolean =
        listOf(Settings.ACTION_VOICE_INPUT_SETTINGS, Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS, Settings.ACTION_SETTINGS)
            .any { action ->
                try {
                    context.startActivity(Intent(action))
                    true
                } catch (_: Exception) {
                    false
                }
            }

    fun addWidget(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < 26) return false
        val manager = context.getSystemService(AppWidgetManager::class.java)
        return manager.isRequestPinAppWidgetSupported &&
            manager.requestPinAppWidget(ComponentName(context, ScanWidget::class.java), null, null)
    }

    fun addTile(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < 33) return false
        context.getSystemService(StatusBarManager::class.java).requestAddTileService(
            ComponentName(context, ScanTileService::class.java), context.getString(R.string.scan_label),
            Icon.createWithResource(context, R.drawable.ic_scan_tile), context.mainExecutor) {}
        return true
    }
}
