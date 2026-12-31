package app.deterministic.todo.deterministic_todo;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** Semble visits cancelled after the clinic's deadline (build 428). Like
 * {@link AgendaSembleConflicts}: opaque hashes in the ledger, day and time
 * only in the notification, never titles or people. */
final class AgendaSembleCancellations {
    static final String CHANNEL = "calendar_semble_cancellations";
    private static final int ID = 7307;
    private AgendaSembleCancellations() {}

    static synchronized int deliver(Context context, List<Map<String, Object>> events) throws Exception {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        NotificationChannel channel = new NotificationChannel(CHANNEL,
            "Cancellazioni tardive Semble", NotificationManager.IMPORTANCE_DEFAULT);
        channel.setDescription("Visite annullate quando di norma il rimborso non è più dovuto");
        channel.setLockscreenVisibility(Notification.VISIBILITY_PRIVATE);
        manager.createNotificationChannel(channel);
        if (!manager.areNotificationsEnabled()
            || manager.getNotificationChannel(CHANNEL).getImportance() == NotificationManager.IMPORTANCE_NONE) return 0;
        Intent open = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
        if (open == null) return 0;
        NotificationLedger ledger = new NotificationLedger(context, "agenda_semble_cancellations");
        List<Map<String, Object>> fresh = ledger.fresh(events);
        for (Map<String, Object> event : fresh) {
            long start = ((Number) event.get("start")).longValue();
            // The visit is gone: the tap opens its day.
            Intent day = new Intent(open).setAction(context.getPackageName() + ".OPEN_CALENDAR")
                .putExtra(CalendarLaunchRequest.EXTRA_EVENT_START, start);
            String tag = "calendar-semble-cancelled-" + event.get("id");
            PendingIntent tap = PendingIntent.getActivity(context, tag.hashCode(), day,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            boolean certain = Boolean.TRUE.equals(event.get("certain"));
            String text = text(start, ((Number) event.get("visitEnd")).longValue(), certain);
            Notification notification = new Notification.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_calendar_notification)
                .setColor(Color.rgb(208, 138, 0))
                .setContentTitle(title(certain)).setContentText(text)
                .setStyle(new Notification.BigTextStyle().bigText(text))
                .setCategory(Notification.CATEGORY_EVENT)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setContentIntent(tap).setAutoCancel(true).build();
            manager.notify(tag, ID, notification);
        }
        ledger.commit();
        return fresh.size();
    }

    static String title(boolean certain) {
        return certain ? "Visita annullata oltre il termine" : "Visita annullata, forse oltre il termine";
    }

    static String text(long start, long end, boolean certain) {
        String when = new SimpleDateFormat("EEE d MMM, HH:mm", Locale.ITALIAN).format(new Date(start))
            + "–" + new SimpleDateFormat("HH:mm", Locale.ITALIAN).format(new Date(end));
        return when + (certain
            ? ". Di norma il paziente non ha diritto al rimborso."
            : ". Controlla in Semble l’ora della cancellazione: oltre il termine di norma il rimborso non è dovuto.");
    }
}
