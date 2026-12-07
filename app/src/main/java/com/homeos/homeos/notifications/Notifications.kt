package com.homeos.homeos.notifications

import com.homeos.homeos.core.tr
import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.homeos.homeos.HomeApp
import com.homeos.homeos.MainActivity
import com.homeos.homeos.core.Dates
import com.homeos.homeos.data.service.ReminderService
import com.homeos.homeos.domain.SourceType
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

class Notifier(private val context: Context) {
    init { createChannels() }

    /** Creates the channels, or renames them in the current language (re-creating an existing channel only updates its name). */
    fun createChannels() {
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = context.getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(NotificationChannel(CH_REMINDERS, tr("Recordatorios", "Reminders"), NotificationManager.IMPORTANCE_HIGH))
            nm.createNotificationChannel(NotificationChannel(CH_ALERTS, tr("Alertas del hogar", "Household alerts"), NotificationManager.IMPORTANCE_DEFAULT))
        }
    }

    fun canNotify(): Boolean = Build.VERSION.SDK_INT < 33 ||
        ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    private fun openApp(target: String?): PendingIntent = PendingIntent.getActivity(
        context, (target ?: "home").hashCode(),
        Intent(context, MainActivity::class.java).putExtra(MainActivity.EXTRA_TARGET, target).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    fun reminder(id: String, title: String, body: String?, source: SourceType?) {
        if (!canNotify()) return
        val target = when (source) { SourceType.BILL -> "finance"; SourceType.TASK -> "tasks"; SourceType.WASTE -> "waste"; SourceType.LAUNDRY -> "laundry"
            SourceType.MAINTENANCE, SourceType.REPAIR -> "maintenance"; SourceType.INVENTORY -> "inventory"; else -> "reminders" }
        val b = NotificationCompat.Builder(context, CH_REMINDERS)
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(title).setContentText(body).setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setAutoCancel(true).setContentIntent(openApp(target))
            .addAction(0, tr("Posponer 1 h", "Snooze 1 h"), action(ReminderReceiver.ACTION_SNOOZE, id))
        if (source == SourceType.TASK) b.addAction(0, tr("Hecho", "Done"), action(ReminderReceiver.ACTION_DONE, id))
        runCatching { NotificationManagerCompat.from(context).notify(id.hashCode(), b.build()) }
    }

    fun alert(title: String, body: String, target: String? = null) {
        if (!canNotify()) return
        val n = NotificationCompat.Builder(context, CH_ALERTS).setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title).setContentText(body).setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setAutoCancel(true).setContentIntent(openApp(target)).build()
        runCatching { NotificationManagerCompat.from(context).notify(("alert:" + title).hashCode(), n) }
    }

    private fun action(action: String, id: String) = PendingIntent.getBroadcast(
        context, (action + id).hashCode(), Intent(context, ReminderReceiver::class.java).setAction(action).putExtra(ReminderReceiver.EXTRA_ID, id),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    fun cancel(id: String) = NotificationManagerCompat.from(context).cancel(id.hashCode())

    companion object {
        const val CH_REMINDERS = "reminders"
        const val CH_ALERTS = "alerts"
    }
}

/** Keeps AlarmManager in step with the reminder table (next 30 days). */
class ReminderScheduler(private val context: Context, private val reminders: () -> ReminderService?) {
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val prefs = context.getSharedPreferences("homeos_alarms", Context.MODE_PRIVATE)

    @Synchronized
    fun rescheduleAll() {
        val service = reminders()
        val upcoming = service?.let { runCatching { it.upcoming() }.getOrDefault(emptyList()) }.orEmpty()
        val now = Dates.nowMs()
        val wanted = upcoming.filter { it.remindAt > now - 86_400_000L }
        val previous = prefs.getStringSet("ids", emptySet()).orEmpty()
        (previous - wanted.map { it.id }.toSet()).forEach { alarms.cancel(pending(it)) }
        wanted.forEach { r ->
            val at = maxOf(r.remindAt, now + 2_000)
            val pi = pending(r.id)
            if (Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()) alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            else alarms.setWindow(AlarmManager.RTC_WAKEUP, at, 10 * 60_000L, pi)
        }
        prefs.edit().putStringSet("ids", wanted.map { it.id }.toSet()).apply()
    }

    fun cancelAll() {
        prefs.getStringSet("ids", emptySet()).orEmpty().forEach { alarms.cancel(pending(it)) }
        prefs.edit().clear().apply()
    }

    private fun pending(id: String) = PendingIntent.getBroadcast(
        context, id.hashCode(), Intent(context, ReminderReceiver::class.java).setAction(ReminderReceiver.ACTION_FIRE).putExtra(ReminderReceiver.EXTRA_ID, id),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra(EXTRA_ID) ?: return
        val c = (context.applicationContext as HomeApp).container
        val result = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                if (c.sessions.current == null) return@launch
                when (intent.action) {
                    ACTION_FIRE -> c.reminders.fired(id)?.let { c.notifier.reminder(id, it.title, it.body, it.sourceType) }
                    ACTION_SNOOZE -> { c.reminders.snooze(id, 60); c.notifier.cancel(id) }
                    ACTION_DONE -> {
                        c.reminders.forSourceOf(id)?.let { taskId -> c.tasks.complete(taskId) }
                        c.notifier.cancel(id)
                    }
                }
                c.reminderScheduler.rescheduleAll()
            } finally { result.finish() }
        }
    }

    companion object {
        const val ACTION_FIRE = "com.homeos.homeos.REMINDER_FIRE"
        const val ACTION_SNOOZE = "com.homeos.homeos.REMINDER_SNOOZE"
        const val ACTION_DONE = "com.homeos.homeos.REMINDER_DONE"
        const val EXTRA_ID = "reminder_id"
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val c = (context.applicationContext as HomeApp).container
        val result = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try { if (c.sessions.current != null) c.reminderScheduler.rescheduleAll() } finally { result.finish() }
        }
    }
}
