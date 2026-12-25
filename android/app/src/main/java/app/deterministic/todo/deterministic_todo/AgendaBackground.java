package app.deterministic.todo.deterministic_todo;

import android.app.job.JobInfo;
import android.app.job.JobScheduler;
import android.content.ComponentName;
import android.content.ContentUris;
import android.content.Context;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.provider.CalendarContract;

import io.flutter.FlutterInjector;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.dart.DartExecutor;
import io.flutter.embedding.engine.loader.FlutterLoader;
import io.flutter.plugin.common.MethodChannel;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.concurrent.TimeUnit;

/**
 * Keeps the web Agenda current without polling: one job wakes only when the
 * phone's calendar provider reports a change, another runs about once an
 * hour for edits queued on the web. Both run Dart, preferably in the app's
 * own engine when it is alive (one Supabase session, never two refreshing
 * the same token), otherwise in a short-lived headless engine.
 *
 * Nothing about events is logged; the fingerprint is a one-way hash.
 */
public final class AgendaBackground {
    static final int CALENDAR_JOB = 7301;
    static final int PERIODIC_JOB = 7302;
    /** One-off retry after a failed upload, with growing delay. */
    static final int RETRY_JOB = 7303;
    static final long CALENDAR_UPDATE_DELAY_MS = TimeUnit.SECONDS.toMillis(5);
    static final long CALENDAR_MAX_DELAY_MS = TimeUnit.MINUTES.toMillis(2);
    private static final String RETRIES = "retries";
    static final String CHANNEL = "app.deterministic.todo/agenda_background";
    private static final String PREFS = "agenda_background";
    private static final String FINGERPRINT = "fingerprint";
    private static final long HEADLESS_TIMEOUT_MS = TimeUnit.SECONDS.toMillis(90);
    private static final long DAY_MS = TimeUnit.DAYS.toMillis(1);

    /** Dart result: upload done, try again on the next trigger, or stop. */
    enum Outcome { DONE, RETRY, STOP }

    interface Callback {
        void finished(Outcome outcome);
    }

    private static MethodChannel appChannel;

    private AgendaBackground() {}

    /** The visible app's engine: background runs go there while it lives. */
    static void attachAppEngine(FlutterEngine engine) {
        MethodChannel channel = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), CHANNEL);
        appChannel = channel;
        engine.addEngineLifecycleListener(new FlutterEngine.EngineLifecycleListener() {
            @Override public void onPreEngineRestart() {}

            @Override public void onEngineWillDestroy() {
                if (appChannel == channel) appChannel = null;
            }
        });
    }

    /**
     * Called by the app once signed in to sync. Content-triggered jobs do
     * not survive a reboot; the persisted hourly job schedules it again.
     */
    static void schedule(Context context) {
        JobScheduler scheduler = context.getSystemService(JobScheduler.class);
        if (scheduler == null) return;
        if (scheduler.getPendingJob(CALENDAR_JOB) == null) scheduleCalendarJob(context);
        if (scheduler.getPendingJob(PERIODIC_JOB) == null) {
            scheduler.schedule(new JobInfo.Builder(PERIODIC_JOB, component(context))
                .setPeriodic(TimeUnit.HOURS.toMillis(1), TimeUnit.MINUTES.toMillis(20))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPersisted(true)
                .build());
        }
    }

    static void cancel(Context context) {
        JobScheduler scheduler = context.getSystemService(JobScheduler.class);
        if (scheduler == null) return;
        scheduler.cancel(CALENDAR_JOB);
        scheduler.cancel(PERIODIC_JOB);
        scheduler.cancel(RETRY_JOB);
        prefs(context).edit().remove(FINGERPRINT).remove(RETRIES).apply();
    }

    /**
     * One-shot by design: re-armed after every run. Changes are batched for
     * a few seconds (a sync adapter writes in bursts), at most two minutes.
     * Until build 361: one minute, at most a quarter of an hour.
     */
    static void scheduleCalendarJob(Context context) {
        JobScheduler scheduler = context.getSystemService(JobScheduler.class);
        if (scheduler == null) return;
        scheduler.schedule(new JobInfo.Builder(CALENDAR_JOB, component(context))
            .addTriggerContentUri(new JobInfo.TriggerContentUri(CalendarContract.CONTENT_URI,
                JobInfo.TriggerContentUri.FLAG_NOTIFY_FOR_DESCENDANTS))
            .setTriggerContentUpdateDelay(CALENDAR_UPDATE_DELAY_MS)
            .setTriggerContentMaxDelay(CALENDAR_MAX_DELAY_MS)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .build());
    }

    /**
     * 2, 4, 8… minutes after consecutive failures, at most an hour (the
     * hourly job covers the rest). Requires network, like the others.
     */
    static long retryDelayMs(int failures) {
        long minutes = 2L << Math.min(Math.max(failures, 0), 5);
        return TimeUnit.MINUTES.toMillis(Math.min(minutes, 60));
    }

    static void scheduleRetry(Context context) {
        JobScheduler scheduler = context.getSystemService(JobScheduler.class);
        if (scheduler == null) return;
        SharedPreferences prefs = prefs(context);
        int failures = prefs.getInt(RETRIES, 0);
        prefs.edit().putInt(RETRIES, failures + 1).apply();
        scheduler.schedule(new JobInfo.Builder(RETRY_JOB, component(context))
            .setMinimumLatency(retryDelayMs(failures))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .build());
    }

    static void resetRetries(Context context) {
        prefs(context).edit().remove(RETRIES).apply();
    }

    static boolean calendarJobPending(Context context) {
        JobScheduler scheduler = context.getSystemService(JobScheduler.class);
        return scheduler != null && scheduler.getPendingJob(CALENDAR_JOB) != null;
    }

    private static ComponentName component(Context context) {
        return new ComponentName(context, AgendaBackgroundJob.class);
    }

    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    /**
     * Hash of what the mirror is built from (the same window), so provider
     * notifications without a real change (sync bookkeeping) cost one query
     * and no Dart. Null when the calendar cannot be read.
     */
    static String fingerprint(Context context, long now) {
        return fingerprint(context, now, 31, 733); // AgendaMirror.daysBack and daysAhead, with a margin.
    }

    /** What the Web copy shows: a change in any of these is uploaded. */
    static final String[] FINGERPRINT_COLUMNS = {
        CalendarContract.Instances.EVENT_ID,
        CalendarContract.Instances.CALENDAR_ID,
        CalendarContract.Instances.BEGIN,
        CalendarContract.Instances.END,
        CalendarContract.Instances.TITLE,
        CalendarContract.Instances.EVENT_LOCATION,
        CalendarContract.Instances.ALL_DAY,
        CalendarContract.Instances.STATUS,
        CalendarContract.Instances.SELF_ATTENDEE_STATUS,
        CalendarContract.Instances.EVENT_TIMEZONE,
        // Meeting links live here: a changed link alone must be uploaded.
        CalendarContract.Instances.DESCRIPTION,
        CalendarContract.Instances.ORGANIZER,
    };

    static String fingerprint(Context context, long now, int pastDays, int futureDays) {
        Uri.Builder uri = CalendarContract.Instances.CONTENT_URI.buildUpon();
        ContentUris.appendId(uri, now - pastDays * DAY_MS);
        ContentUris.appendId(uri, now + futureDays * DAY_MS);
        try (Cursor cursor = context.getContentResolver().query(uri.build(), FINGERPRINT_COLUMNS, null, null,
                CalendarContract.Instances.BEGIN + " ASC, " + CalendarContract.Instances.EVENT_ID + " ASC")) {
            if (cursor == null) return null;
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            while (cursor.moveToNext()) {
                for (int i = 0; i < FINGERPRINT_COLUMNS.length; i++) {
                    String value = cursor.isNull(i) ? "\u0000" : cursor.getString(i);
                    digest.update(value.getBytes(StandardCharsets.UTF_8));
                    digest.update((byte) 0x1f);
                }
                digest.update((byte) 0x1e);
            }
            // The window moves daily: a new day is a change too.
            digest.update(Long.toString(now / DAY_MS).getBytes(StandardCharsets.UTF_8));
            return hex(digest.digest());
        } catch (SecurityException denied) {
            return null;
        } catch (Exception failed) {
            return null;
        }
    }

    static String hex(byte[] bytes) {
        StringBuilder out = new StringBuilder(bytes.length * 2);
        for (byte b : bytes) out.append(String.format("%02x", b));
        return out.toString();
    }

    static boolean sameFingerprint(Context context, String fingerprint) {
        return fingerprint != null && fingerprint.equals(prefs(context).getString(FINGERPRINT, null));
    }

    static void saveFingerprint(Context context, String fingerprint) {
        if (fingerprint != null) prefs(context).edit().putString(FINGERPRINT, fingerprint).apply();
    }

    /** Runs the Dart side with [reason] ("calendar" or "periodic"). Main thread. */
    static void run(Context context, String reason, Callback callback) {
        run(context, reason, null, callback);
    }

    /**
     * Jobs woken together (calendar change and retry) join a run with the
     * same reason and calendar [fingerprint] instead of doing the same work
     * twice; a different fingerprint runs on its own, after it in Dart.
     */
    static void run(Context context, String reason, String fingerprint, Callback callback) {
        String key = joinKey(reason, fingerprint);
        java.util.List<Callback> waiting = RUNNING.get(key);
        if (waiting != null) {
            waiting.add(callback);
            recordJoined(context);
            return;
        }
        java.util.List<Callback> joined = new java.util.ArrayList<>();
        joined.add(callback);
        RUNNING.put(key, joined);
        Callback all = outcome -> {
            RUNNING.remove(key);
            for (Callback each : joined) each.finished(outcome);
        };
        MethodChannel channel = appChannel;
        if (channel != null) {
            channel.invokeMethod("run", reason, resultTo(context.getApplicationContext(), reason, all));
            return;
        }
        runHeadless(context.getApplicationContext(), reason, all);
    }

    static String joinKey(String reason, String fingerprint) {
        return reason + "|" + (fingerprint == null ? "" : fingerprint);
    }

    /** Main thread only, like [run]. */
    private static final java.util.Map<String, java.util.List<Callback>> RUNNING = new java.util.HashMap<>();

    private static void runHeadless(Context app, String reason, Callback callback) {
        Handler main = new Handler(Looper.getMainLooper());
        FlutterLoader loader = FlutterInjector.instance().flutterLoader();
        loader.startInitialization(app);
        loader.ensureInitializationCompleteAsync(app, null, main, () -> {
            FlutterEngine engine = new FlutterEngine(app);
            AgendaChannel.registerHandlers(app, engine);
            final boolean[] finished = {false};
            Callback once = outcome -> {
                if (finished[0]) return;
                finished[0] = true;
                main.removeCallbacksAndMessages(engine);
                engine.destroy();
                callback.finished(outcome);
            };
            main.postAtTime(() -> {
                    if (!finished[0]) recordRetry(app, reason, "headless_timeout");
                    once.finished(Outcome.RETRY);
                }, engine,
                android.os.SystemClock.uptimeMillis() + HEADLESS_TIMEOUT_MS);
            MethodChannel channel = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), CHANNEL);
            channel.setMethodCallHandler((call, result) -> {
                if (!call.method.equals("ready")) {
                    result.notImplemented();
                    return;
                }
                result.success(null);
                channel.invokeMethod("run", reason, resultTo(app, reason, once));
            });
            engine.getDartExecutor().executeDartEntrypoint(
                new DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "agendaBackgroundMain"));
        });
    }

    private static MethodChannel.Result resultTo(Context context, String reason, Callback callback) {
        return new MethodChannel.Result() {
            @Override public void success(Object value) {
                Outcome outcome = parse(value);
                if (outcome == Outcome.RETRY) recordRetry(context, reason, cause(value));
                callback.finished(outcome);
            }

            @Override public void error(String code, String message, Object details) {
                recordRetry(context, reason, "channel_error");
                callback.finished(Outcome.RETRY);
            }

            @Override public void notImplemented() {
                // The app is up but not signed in to sync yet.
                recordRetry(context, reason, "app_not_attached");
                callback.finished(Outcome.RETRY);
            }
        };
    }

    static Outcome parse(Object value) {
        if ("done".equals(value)) return Outcome.DONE;
        if ("stop".equals(value)) return Outcome.STOP;
        return Outcome.RETRY;
    }

    /**
     * Content-free cause of a retry, as sent by Dart ("retry:mirror_no_access")
     * or added here; anything unexpected is reduced to a fixed word.
     */
    static String cause(Object value) {
        if (!(value instanceof String)) return value == null ? "null_result" : "unexpected_result";
        String text = (String) value;
        if (!text.startsWith("retry:")) return "retry".equals(text) ? "unspecified" : "unexpected_result";
        String detail = text.substring("retry:".length());
        return detail.matches("[A-Za-z0-9_]{1,64}") ? detail : "unexpected_result";
    }

    /** Last retry causes for the debug provider: counts per cause, no content. */
    static void recordRetry(Context context, String reason, String cause) {
        SharedPreferences prefs = prefs(context);
        String key = "cause_count:" + cause;
        prefs.edit()
            .putString("last_retry_cause", cause)
            .putString("last_retry_reason", reason)
            .putLong("last_retry_at", System.currentTimeMillis())
            .putInt(key, prefs.getInt(key, 0) + 1)
            .apply();
    }

    static void recordJoined(Context context) {
        SharedPreferences prefs = prefs(context);
        prefs.edit().putInt("joined_runs", prefs.getInt("joined_runs", 0) + 1).apply();
    }

    static SharedPreferences debugPrefs(Context context) {
        return prefs(context);
    }
}
