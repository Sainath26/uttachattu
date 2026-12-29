package dev.uttachathu.uttachathu

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/** Reminders on this phone only. They are saved because Android forgets alarms when it restarts. */
object Reminders {
    private const val CHANNEL = "dates"

    private fun store(context: Context) = context.getSharedPreferences("reminders", Context.MODE_PRIVATE)

    fun all(context: Context): List<JSONObject> {
        val saved = JSONArray(store(context).getString("all", "[]"))
        return (0 until saved.length()).map(saved::getJSONObject)
    }

    private fun save(context: Context, reminders: List<JSONObject>) =
        store(context).edit().putString("all", JSONArray(reminders).toString()).apply()

    fun add(context: Context, reminder: JSONObject) {
        save(context, all(context).filter { it.getInt("id") != reminder.getInt("id") } + reminder)
        schedule(context, reminder)
    }

    fun remove(context: Context, id: Int) {
        save(context, all(context).filter { it.getInt("id") != id })
        context.getSystemService(AlarmManager::class.java).cancel(alarm(context, id))
    }

    /** Within a few minutes is close enough, so this needs no permission for exact alarms. */
    fun schedule(context: Context, reminder: JSONObject) =
        context.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP, reminder.getLong("at"), alarm(context, reminder.getInt("id")))

    private fun alarm(context: Context, id: Int) = PendingIntent.getBroadcast(
        context, id, Intent(context, ReminderReceiver::class.java).putExtra("id", id),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    @Suppress("DEPRECATION")
    fun show(context: Context, id: Int) {
        val reminder = all(context).firstOrNull { it.getInt("id") == id } ?: return
        save(context, all(context).filter { it.getInt("id") != id })
        val manager = context.getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Uttachathu", NotificationManager.IMPORTANCE_DEFAULT))
            Notification.Builder(context, CHANNEL)
        } else {
            Notification.Builder(context)
        }
        val open = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        manager.notify(id, builder
            .setSmallIcon(R.drawable.ic_scan_tile)
            .setContentTitle(reminder.getString("title"))
            .setContentText(reminder.getString("body"))
            .setStyle(Notification.BigTextStyle().bigText(reminder.getString("body")))
            .setContentIntent(open)
            .setAutoCancel(true)
            .build())
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            // One that came due while the phone was off is shown now.
            Reminders.all(context).forEach { Reminders.schedule(context, it) }
        } else {
            Reminders.show(context, intent.getIntExtra("id", 0))
        }
    }
}
