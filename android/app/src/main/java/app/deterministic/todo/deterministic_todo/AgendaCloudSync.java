package app.deterministic.todo.deterministic_todo;

import android.content.ContentResolver;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.os.SystemClock;
import android.provider.CalendarContract;

/**
 * Asks Android to sync the calendar accounts now, like the refresh button of
 * a calendar app: one manual, expedited request for the calendar authority.
 *
 * <p>No account is named. Since build 363: with targetSdk above 30 Android
 * silently drops a request for a single account the caller has no access to,
 * and Todo only reads the calendar, so the per-account requests of build 362
 * never reached Google. A request without an account is allowed and covers
 * every synced calendar account (Google, Exchange, Outlook): that is why it
 * is throttled to one every two minutes per process. Nothing personal is
 * logged; the outcome is kept for the {@code todo_sync_debug} provider.
 */
final class AgendaCloudSync {
    static final long MIN_INTERVAL_MS = 120_000;
    private static final String PREFS = "agenda_cloud_sync";
    private static long lastRequest = Long.MIN_VALUE;

    private AgendaCloudSync() {}

    /** False within [MIN_INTERVAL_MS] of the previous request. */
    static boolean due(long last, long now) {
        return last == Long.MIN_VALUE || now - last >= MIN_INTERVAL_MS;
    }

    static Bundle extras() {
        Bundle extras = new Bundle();
        extras.putBoolean(ContentResolver.SYNC_EXTRAS_MANUAL, true);
        extras.putBoolean(ContentResolver.SYNC_EXTRAS_EXPEDITED, true);
        return extras;
    }

    static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    /**
     * True when a request was sent; false when throttled or refused. A
     * [force]d request (the user's pull, build 390) skips the throttle.
     */
    static synchronized boolean request(Context context, boolean force) {
        long now = SystemClock.elapsedRealtime();
        SharedPreferences.Editor log = prefs(context).edit();
        if (!force && !due(lastRequest, now)) {
            log.putInt("throttled", prefs(context).getInt("throttled", 0) + 1).apply();
            return false;
        }
        lastRequest = now;
        log.putLong("last_at", System.currentTimeMillis());
        try {
            ContentResolver.requestSync(null, CalendarContract.AUTHORITY, extras());
            log.putString("last_result", "requested")
                .putInt("requested", prefs(context).getInt("requested", 0) + 1)
                .apply();
            return true;
        } catch (RuntimeException refused) {
            log.putString("last_result", "refused_" + refused.getClass().getSimpleName()).apply();
            return false;
        }
    }
}
