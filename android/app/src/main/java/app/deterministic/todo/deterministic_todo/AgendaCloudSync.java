package app.deterministic.todo.deterministic_todo;

import android.accounts.Account;
import android.content.ContentResolver;
import android.content.Context;
import android.database.Cursor;
import android.os.Bundle;
import android.os.SystemClock;
import android.provider.CalendarContract;

import java.util.LinkedHashSet;
import java.util.Set;

/**
 * Asks Android to sync the synced calendar accounts now, like the refresh
 * button of a calendar app: a manual, expedited request to each account's
 * calendar sync adapter. Accounts come from the Calendars table (READ_CALENDAR
 * only, no account permission); local calendars are skipped. The sync itself
 * runs in the system sync adapter, so this returns at once and the provider
 * observer sees the result. Throttled per process; nothing is logged.
 */
final class AgendaCloudSync {
    static final long MIN_INTERVAL_MS = 10_000;
    private static long lastRequest = Long.MIN_VALUE;

    private AgendaCloudSync() {}

    /** False within [MIN_INTERVAL_MS] of the previous request. */
    static boolean due(long last, long now) {
        return last == Long.MIN_VALUE || now - last >= MIN_INTERVAL_MS;
    }

    /** Number of accounts asked to sync; 0 when throttled or none. */
    static synchronized int request(Context context) {
        long now = SystemClock.elapsedRealtime();
        if (!due(lastRequest, now)) return 0;
        lastRequest = now;
        Set<String> seen = new LinkedHashSet<>();
        int asked = 0;
        try (Cursor cursor = context.getContentResolver().query(
                CalendarContract.Calendars.CONTENT_URI,
                new String[] {CalendarContract.Calendars.ACCOUNT_NAME,
                    CalendarContract.Calendars.ACCOUNT_TYPE},
                CalendarContract.Calendars.SYNC_EVENTS + " = 1", null, null)) {
            if (cursor == null) return 0;
            while (cursor.moveToNext()) {
                String name = cursor.getString(0);
                String type = cursor.getString(1);
                if (name == null || type == null
                    || CalendarContract.ACCOUNT_TYPE_LOCAL.equals(type)
                    || !seen.add(type + '\n' + name)) continue;
                Bundle extras = new Bundle();
                extras.putBoolean(ContentResolver.SYNC_EXTRAS_MANUAL, true);
                extras.putBoolean(ContentResolver.SYNC_EXTRAS_EXPEDITED, true);
                try {
                    ContentResolver.requestSync(new Account(name, type), CalendarContract.AUTHORITY, extras);
                    asked++;
                } catch (RuntimeException refused) {
                    // One account refused (e.g. removed meanwhile): try the others.
                }
            }
        }
        return asked;
    }
}
