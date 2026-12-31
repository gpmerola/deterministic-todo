package app.deterministic.todo.deterministic_todo;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.util.AtomicFile;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/** «DNA?» at the end of a Semble visit (build 435): a tap marks it, a swipe
 * means the patient came. One alarm for the next visit; no network, no
 * engine. The file holds instants and calendar ids, never titles or people,
 * and stays out of Android backups. */
final class AgendaSembleDna {
    static final String CHANNEL = "calendar_semble_dna";
    static final String ACTION = "semble.dna.";
    private static final String ASK = ACTION + "ask", YES = ACTION + "yes", UNDO = ACTION + "undo";
    private static final String START = "start", TAG = "calendar-semble-dna-";
    private static final int ID = 7313;
    private static final long HOUR = 3_600_000L, DAY = 24 * HOUR;
    /** A visit over for longer is not asked about any more. */
    static final long LATE = 6 * HOUR;
    /** Marks are kept as long as the history they join. */
    static final long KEEP = 400 * DAY;
    private AgendaSembleDna() {}

    private static AtomicFile file(Context context) {
        return new AtomicFile(new File(context.getNoBackupFilesDir(), "semble_dna.json"));
    }

    private static JSONObject read(Context context) throws Exception {
        try {
            return new JSONObject(new String(file(context).readFully(), StandardCharsets.UTF_8));
        } catch (FileNotFoundException none) {
            return new JSONObject();
        }
    }

    private static void write(Context context, JSONObject state) throws Exception {
        AtomicFile file = file(context);
        FileOutputStream out = file.startWrite();
        try {
            out.write(state.toString().getBytes(StandardCharsets.UTF_8));
            file.finishWrite(out);
        } catch (Exception error) {
            file.failWrite(out);
            throw error;
        }
    }

    private static JSONObject object(JSONObject state, String name) throws Exception {
        JSONObject found = state.optJSONObject(name);
        if (found == null) state.put(name, found = new JSONObject());
        return found;
    }

    /** The visits to ask about; an empty list also takes back open questions. */
    static synchronized void plan(Context context, List<Map<String, Object>> events) throws Exception {
        JSONObject state = read(context);
        JSONArray plan = new JSONArray();
        for (Map<String, Object> event : events) plan.put(new JSONObject(event));
        state.put("plan", plan);
        write(context, state);
        if (events.isEmpty()) {
            NotificationManager manager = context.getSystemService(NotificationManager.class);
            for (android.service.notification.StatusBarNotification posted : manager.getActiveNotifications())
                if (posted.getId() == ID) manager.cancel(posted.getTag(), ID);
        }
        arm(context);
    }

    /** Starts of the visits marked by the user. */
    static synchronized List<Long> marks(Context context) throws Exception {
        List<Long> starts = new ArrayList<>();
        for (Iterator<String> keys = object(read(context), "marks").keys(); keys.hasNext();)
            starts.add(Long.parseLong(keys.next()));
        return starts;
    }

    static synchronized void mark(Context context, long start, boolean dna) throws Exception {
        JSONObject state = read(context);
        JSONObject marks = object(state, "marks");
        if (dna) marks.put(Long.toString(start), true); else marks.remove(Long.toString(start));
        prune(marks, System.currentTimeMillis() - KEEP);
        // Answered: from the Calendar too, the question does not come (back).
        object(state, "asked").put(Long.toString(start), true);
        write(context, state);
        context.getSystemService(NotificationManager.class).cancel(TAG + start, ID);
    }

    /** Drops the instants before {@code oldest}. */
    static void prune(JSONObject instants, long oldest) {
        for (Iterator<String> keys = instants.keys(); keys.hasNext();)
            if (Long.parseLong(keys.next()) < oldest) keys.remove();
    }

    private static PendingIntent broadcast(Context context, String action, long start) {
        return PendingIntent.getBroadcast(context, (action + start).hashCode(),
            new Intent(context, AgendaReminderReceiver.class).setAction(action).putExtra(START, start),
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    static boolean due(long at, long now) { return at <= now && at > now - LATE; }

    static synchronized void arm(Context context) throws Exception {
        JSONObject state = read(context);
        JSONArray plan = state.optJSONArray("plan");
        JSONObject asked = object(state, "asked");
        AlarmManager manager = context.getSystemService(AlarmManager.class);
        PendingIntent alarm = broadcast(context, ASK, 0);
        manager.cancel(alarm);
        long now = System.currentTimeMillis(), next = Long.MAX_VALUE;
        for (int i = 0; plan != null && i < plan.length(); i++) {
            JSONObject visit = plan.getJSONObject(i);
            long at = visit.getLong("at");
            if (!asked.has(visit.getString(START)) && (at > now || due(at, now))) next = Math.min(next, at);
        }
        if (next == Long.MAX_VALUE) return;
        next = Math.max(now + 1000, next);
        try {
            if (AgendaReminders.exact(context)) manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, alarm);
            else manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, alarm);
        } catch (SecurityException revoked) {
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, alarm);
        }
    }

    static void handle(Context context, Intent intent) throws Exception {
        long start = intent.getLongExtra(START, 0);
        if (YES.equals(intent.getAction())) {
            mark(context, start, true);
            post(context, start, true);
        } else if (UNDO.equals(intent.getAction())) {
            mark(context, start, false);
            post(context, start, false);
        } else ask(context);
    }

    private static synchronized void ask(Context context) throws Exception {
        JSONObject state = read(context);
        JSONArray plan = state.optJSONArray("plan");
        JSONObject asked = object(state, "asked");
        long now = System.currentTimeMillis();
        prune(asked, now - 30 * DAY);
        for (int i = 0; plan != null && i < plan.length(); i++) {
            JSONObject visit = plan.getJSONObject(i);
            String start = visit.getString(START);
            if (asked.has(start) || !due(visit.getLong("at"), now)) continue;
            // Saved before posting: a retry or a reboot cannot ask twice.
            asked.put(start, true);
            write(context, state);
            // Cancelled or moved since the plan was made: nothing to ask.
            if (AgendaReminders.stillExists(context, new JSONObject(visit.toString())))
                post(context, visit.getLong(START), false);
        }
        arm(context);
    }

    /** The question, or in its place the answer with its «Annulla». */
    private static void post(Context context, long start, boolean marked) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        NotificationChannel channel = new NotificationChannel(CHANNEL, "DNA a fine visita",
            NotificationManager.IMPORTANCE_HIGH);
        channel.setDescription("Tocca se il paziente non si è presentato, scarta se è venuto");
        channel.setLockscreenVisibility(Notification.VISIBILITY_PRIVATE);
        channel.setSound(null, null);
        channel.enableVibration(true);
        manager.createNotificationChannel(channel);
        if (!manager.areNotificationsEnabled()) return;
        String time = new SimpleDateFormat("HH:mm", Locale.ITALIAN).format(new Date(start));
        Notification.Builder builder = new Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_calendar_notification)
            .setColor(Color.rgb(208, 138, 0))
            .setContentTitle(title(time, marked)).setContentText(text(marked))
            .setCategory(Notification.CATEGORY_EVENT)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            // Replaced by hand: the automatic cancel would race the answer.
            .setAutoCancel(false).setOnlyAlertOnce(true)
            .setContentIntent(broadcast(context, marked ? UNDO : YES, start))
            .setTimeoutAfter(marked ? 60_000 : 12 * HOUR);
        manager.notify(TAG + start, ID, builder.build());
    }

    static String title(String time, boolean marked) {
        return marked ? "Segnata DNA, visita delle " + time : "DNA? Visita delle " + time;
    }

    static String text(boolean marked) {
        return marked ? "Tocca per annullare" : "Tocca se non si è presentato, scarta se è venuto";
    }
}
