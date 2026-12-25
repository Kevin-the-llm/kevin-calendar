package io.github.kevin_the_llm.kevincalendar

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context

/**
 * About once an hour, asks home what changed and plans the reminders again.
 * That is how a phone whose app is closed hears of an event that someone else
 * made. Dart does the work (lib/ui/app.dart).
 */
class SyncJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        CalendarEngine.get(this)
        CalendarEngine.bridge.sync { jobFinished(params, false) }
        return true
    }

    /** Android took the network or the time away. True asks for another try. */
    override fun onStopJob(params: JobParameters): Boolean = true

    companion object {
        private const val ID = 1
        private const val ONE_HOUR = 60 * 60 * 1000L

        /** Starts the job, unless it is there already. It outlives a restart. */
        fun start(context: Context) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (scheduler.getPendingJob(ID) != null) return
            val job = JobInfo.Builder(ID, ComponentName(context, SyncJob::class.java))
                .setPeriodic(ONE_HOUR)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPersisted(true)
                .build()
            scheduler.schedule(job)
        }

        fun stop(context: Context) = context.getSystemService(JobScheduler::class.java).cancel(ID)
    }
}
