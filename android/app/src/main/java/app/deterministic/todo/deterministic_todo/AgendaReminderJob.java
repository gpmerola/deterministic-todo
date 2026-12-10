package app.deterministic.todo.deterministic_todo;

import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.provider.CalendarContract;
import java.util.concurrent.TimeUnit;

/** Independent of sign-in and connectivity; provider trigger plus daily horizon. */
public final class AgendaReminderJob extends JobService {
    static final int CHANGED = 7310, DAILY = 7311, REFRESH = 7312;
    /**
     * Provider batch (build 364): run after 30 s without further changes and
     * never more than 2 min after the first one, so a Google sync burst wakes
     * the app once. Changes made in Todo refresh at once from the app; a
     * reminder that fell due while the batch waited is still kept
     * ({@link AgendaReminders#noteProviderChange}).
     */
    static final long CHANGE_QUIET_MS = TimeUnit.SECONDS.toMillis(30);
    static final long CHANGE_MAX_DELAY_MS = TimeUnit.MINUTES.toMillis(2);
    private static ComponentName component(Context c) { return new ComponentName(c, AgendaReminderJob.class); }
    static void schedule(Context c) {
        JobScheduler jobs = c.getSystemService(JobScheduler.class);
        JobInfo pending = jobs.getPendingJob(CHANGED);
        // An update keeps the job queued by the previous build: replace it
        // when its batch delays differ (build 364).
        if (pending == null || !current(pending.getTriggerContentUpdateDelay(),
                pending.getTriggerContentMaxDelay())) content(c);
        if (jobs.getPendingJob(DAILY) == null) jobs.schedule(new JobInfo.Builder(DAILY, component(c))
            .setPeriodic(TimeUnit.DAYS.toMillis(1)).setPersisted(true).build());
    }
    static boolean current(long updateDelay, long maxDelay) {
        return updateDelay == CHANGE_QUIET_MS && maxDelay == CHANGE_MAX_DELAY_MS;
    }
    private static void content(Context c) {
        c.getSystemService(JobScheduler.class).schedule(new JobInfo.Builder(CHANGED, component(c))
            .addTriggerContentUri(new JobInfo.TriggerContentUri(CalendarContract.CONTENT_URI,
                JobInfo.TriggerContentUri.FLAG_NOTIFY_FOR_DESCENDANTS))
            .setTriggerContentUpdateDelay(CHANGE_QUIET_MS).setTriggerContentMaxDelay(CHANGE_MAX_DELAY_MS).build());
    }
    static void refreshSoon(Context c) {
        if (!AgendaReminders.active(c)) return;
        schedule(c);
        c.getSystemService(JobScheduler.class).schedule(new JobInfo.Builder(REFRESH, component(c))
            .setMinimumLatency(1000).build());
    }
    static void cancel(Context c) {
        JobScheduler jobs = c.getSystemService(JobScheduler.class);
        jobs.cancel(CHANGED); jobs.cancel(DAILY); jobs.cancel(REFRESH);
    }
    private static final java.util.concurrent.ExecutorService IO = java.util.concurrent.Executors.newSingleThreadExecutor();
    private final java.util.Set<JobParameters> running = new java.util.HashSet<>();

    @Override public boolean onStartJob(JobParameters params) {
        running.add(params);
        android.os.Handler main = new android.os.Handler(android.os.Looper.getMainLooper());
        IO.execute(() -> {
            String fingerprint = AgendaBackground.fingerprint(this, System.currentTimeMillis(), 0, 8);
            boolean unchanged = fingerprint != null && fingerprint.equals(
                AgendaReminders.prefs(this).getString("fingerprint", null));
            main.post(() -> {
                if (!running.contains(params)) return;
                if (params.getJobId() == CHANGED && unchanged) {
                    finish(params, AgendaBackground.Outcome.DONE, fingerprint);
                } else {
                    if (params.getJobId() == CHANGED)
                        AgendaReminders.noteProviderChange(this, System.currentTimeMillis());
                    AgendaBackground.run(getApplicationContext(), "reminders", fingerprint,
                        outcome -> finish(params, outcome, fingerprint));
                }
            });
        });
        return true;
    }

    private void finish(JobParameters params, AgendaBackground.Outcome outcome, String fingerprint) {
        if (!running.remove(params)) return;
        if (outcome == AgendaBackground.Outcome.DONE && fingerprint != null)
            AgendaReminders.prefs(this).edit().putString("fingerprint", fingerprint).apply();
        jobFinished(params, outcome == AgendaBackground.Outcome.RETRY && params.getJobId() != CHANGED);
        if (AgendaReminders.active(this)) {
            if (params.getJobId() == CHANGED) content(this);
            schedule(this);
            if (outcome == AgendaBackground.Outcome.RETRY && params.getJobId() == CHANGED) refreshSoon(this);
        }
    }

    @Override public boolean onStopJob(JobParameters params) {
        running.remove(params);
        return true;
    }
}
