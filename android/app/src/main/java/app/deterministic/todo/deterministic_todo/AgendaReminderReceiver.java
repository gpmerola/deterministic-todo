package app.deterministic.todo.deterministic_todo;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;

/** Restores local alarms after reboot/update/time changes, without cloud. */
public final class AgendaReminderReceiver extends BroadcastReceiver {
    private static final ExecutorService IO = Executors.newSingleThreadExecutor();
    @Override public void onReceive(Context context, Intent intent) {
        String action = String.valueOf(intent.getAction());
        if (Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)) {
            DownloadedApkCleanup.runAsync(context);
        }
        PendingResult pending = goAsync();
        IO.execute(() -> {
            try {
                if (action.startsWith(AgendaSembleDna.ACTION)) dna(context, intent);
                else {
                    if (!action.equals("calendar.remind")) dna(context, null);
                    remind(context, action);
                }
            } finally { pending.finish(); }
        });
    }

    /** Independent of the reminders: either may be off or fail alone. */
    private static void dna(Context context, Intent answer) {
        try {
            if (answer == null) AgendaSembleDna.arm(context);
            else AgendaSembleDna.handle(context, answer);
        } catch (Exception ignored) {
            // The next plan arms the alarm again.
        }
    }

    private static void remind(Context context, String action) {
        try {
            if (action.equals("calendar.remind")) AgendaReminders.deliver(context);
            else if (AgendaReminders.active(context)) {
                AgendaReminders.arm(context);
                AgendaReminderJob.refreshSoon(context);
            }
        } catch (Exception ignored) {
            // No titles, identifiers or calendar data in diagnostics.
            AgendaReminderJob.refreshSoon(context);
        }
    }
}
