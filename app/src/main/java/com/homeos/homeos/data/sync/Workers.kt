package com.homeos.homeos.data.sync

import com.homeos.homeos.core.tr
import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.homeos.homeos.HomeApp
import com.homeos.homeos.core.Dates
import java.time.Duration
import java.time.LocalTime
import java.util.concurrent.TimeUnit

class SyncWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val app = applicationContext as HomeApp
        val session = app.container.sessions.current ?: return Result.success()
        if (!session.cloud || !app.container.cloudConfigured) return Result.success()
        return try {
            app.container.sync.sync()
            runCatching { app.container.reminderScheduler.rescheduleAll() }
            app.container.lastSyncError.value = null
            Result.success()
        } catch (e: Exception) {
            app.container.lastSyncError.value = e.message
            if (runAttemptCount < 5) Result.retry() else Result.failure()
        }
    }

    companion object {
        private val network = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()

        /** Debounced sync after local changes. */
        fun requestSoon(context: Context) {
            WorkManager.getInstance(context).enqueueUniqueWork("sync-now", ExistingWorkPolicy.REPLACE,
                OneTimeWorkRequestBuilder<SyncWorker>().setConstraints(network).setInitialDelay(3, TimeUnit.SECONDS).build())
        }

        fun schedulePeriodic(context: Context) {
            WorkManager.getInstance(context).enqueueUniquePeriodicWork("sync-periodic", ExistingPeriodicWorkPolicy.KEEP,
                PeriodicWorkRequestBuilder<SyncWorker>(15, TimeUnit.MINUTES).setConstraints(network).build())
        }

        fun cancelAll(context: Context) {
            WorkManager.getInstance(context).cancelUniqueWork("sync-now")
            WorkManager.getInstance(context).cancelUniqueWork("sync-periodic")
        }
    }
}

/** Daily housekeeping: refresh the alarm window, stock alerts, monthly report notice (A9). */
class DailyWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val c = (applicationContext as HomeApp).container
        if (c.sessions.current == null) return Result.success()
        runCatching { c.reminderScheduler.rescheduleAll() }
        runCatching {
            val low = c.inventory.lowStock(); val expiring = c.inventory.expiring()
            if (low.isNotEmpty() || expiring.isNotEmpty()) {
                c.notifier.alert(tr("Revisa tu inventario", "Check your inventory"), buildList {
                    if (low.isNotEmpty()) add(tr("${low.size} con bajo inventario", "${low.size} low on stock"))
                    if (expiring.isNotEmpty()) add(tr("${expiring.size} por vencer", "${expiring.size} expiring soon"))
                }.joinToString(" · "), "inventory")
            }
        }
        val today = Dates.today()
        if (today.dayOfMonth == 1) runCatching {
            val prev = java.time.YearMonth.from(today).minusMonths(1)
            c.notifier.alert(tr("Reporte de ${Dates.showMonth(prev)}", "${Dates.showMonth(prev)} report"), tr("Tu reporte mensual está listo. Ábrelo para verlo o enviarlo por correo.", "Your monthly report is ready. Open it to view or email it."), "reports")
        }
        return Result.success()
    }

    companion object {
        fun schedule(context: Context) {
            val now = LocalTime.now(Dates.zone)
            val target = LocalTime.of(8, 0)
            val delay = Duration.between(now, target).let { if (it.isNegative) it.plusDays(1) else it }
            WorkManager.getInstance(context).enqueueUniquePeriodicWork("daily", ExistingPeriodicWorkPolicy.KEEP,
                PeriodicWorkRequestBuilder<DailyWorker>(1, TimeUnit.DAYS).setInitialDelay(delay.toMinutes(), TimeUnit.MINUTES).build())
        }
    }
}
