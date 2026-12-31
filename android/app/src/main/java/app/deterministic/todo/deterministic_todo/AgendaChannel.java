package app.deterministic.todo.deterministic_todo;

import android.content.ContentUris;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.provider.CalendarContract;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * One Instances query per range for the Agenda. The calendar plugin runs two
 * extra queries per event (attendees, reminders) and ships whole HTML invite
 * bodies; the Agenda needs neither. Descriptions are reduced to meeting URLs
 * here and never logged.
 */
public final class AgendaChannel {
    private static final ExecutorService IO = Executors.newSingleThreadExecutor();
    private static final Pattern URL = Pattern.compile("https://[^\\s<>\"]+");
    /** Meet codes also written without a scheme (build 384). */
    private static final Pattern MEET = Pattern.compile(
        "(?:https?://)?meet\\.google\\.com/[a-z]+-[a-z]+-[a-z]+");
    private static final String[] PROJECTION = {
        CalendarContract.Instances.EVENT_ID,
        CalendarContract.Instances.CALENDAR_ID,
        CalendarContract.Instances.TITLE,
        CalendarContract.Instances.EVENT_LOCATION,
        CalendarContract.Instances.DESCRIPTION,
        CalendarContract.Instances.BEGIN,
        CalendarContract.Instances.END,
        CalendarContract.Instances.ALL_DAY,
        CalendarContract.Instances.STATUS,
        CalendarContract.Instances.RRULE,
        CalendarContract.Instances.SELF_ATTENDEE_STATUS,
        CalendarContract.Instances.EVENT_TIMEZONE,
        CalendarContract.Instances.IS_ORGANIZER,
        CalendarContract.Instances.ORIGINAL_ID,
    };

    private AgendaChannel() {}

    /** The visible app's engine: also receives background runs. */
    public static void register(Context context, FlutterEngine engine) {
        registerHandlers(context.getApplicationContext(), engine);
        AgendaBackground.attachAppEngine(engine);
    }

    static void registerHandlers(Context context, FlutterEngine engine) {
        Context app = context.getApplicationContext();
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "app.deterministic.todo/agenda")
            .setMethodCallHandler((call, result) -> {
                if (call.method.equals("revision")) {
                    result.success(AgendaRevision.read(app));
                    return;
                }

                if (call.method.equals("notifyUrgentVisits")) {
                    Handler main = new Handler(Looper.getMainLooper());
                    IO.execute(() -> {
                        try {
                            int count = AgendaUrgentVisits.deliver(app, call.argument("events"));
                            main.post(() -> result.success(count));
                        } catch (Exception error) {
                            main.post(() -> result.error("urgent_visits_failed", "Avviso visite urgenti non disponibile.", null));
                        }
                    });
                    return;
                }
                if (call.method.equals("notifySembleConflicts")) {
                    Handler main = new Handler(Looper.getMainLooper());
                    IO.execute(() -> {
                        try {
                            int count = AgendaSembleConflicts.deliver(app, call.argument("events"));
                            main.post(() -> result.success(count));
                        } catch (Exception error) {
                            main.post(() -> result.error("semble_conflicts_failed", "Avviso Semble non disponibile.", null));
                        }
                    });
                    return;
                }
                if (call.method.equals("notifySembleCancellations")) {
                    Handler main = new Handler(Looper.getMainLooper());
                    IO.execute(() -> {
                        try {
                            int count = AgendaSembleCancellations.deliver(app, call.argument("events"));
                            main.post(() -> result.success(count));
                        } catch (Exception error) {
                            main.post(() -> result.error("semble_cancellations_failed", "Avviso Semble non disponibile.", null));
                        }
                    });
                    return;
                }
                if (call.method.endsWith("SembleDna")) {
                    Handler main = new Handler(Looper.getMainLooper());
                    IO.execute(() -> {
                        try {
                            if (call.method.equals("planSembleDna")) {
                                AgendaSembleDna.plan(app, call.argument("events"));
                            } else if (call.method.equals("markSembleDna")) {
                                AgendaSembleDna.mark(app, ((Number) call.argument("start")).longValue(),
                                    Boolean.TRUE.equals(call.argument("dna")));
                            }
                            List<Long> marks = AgendaSembleDna.marks(app);
                            main.post(() -> result.success(marks));
                        } catch (Exception error) {
                            main.post(() -> result.error("semble_dna_failed", "DNA non disponibili.", null));
                        }
                    });
                    return;
                }
                if (call.method.equals("beginReminders")) {
                    result.success(AgendaReminders.begin(app));
                    return;
                }
                if (call.method.equals("reminderStatus")) {
                    result.success(AgendaReminders.status(app));
                    return;
                }
                if (call.method.equals("replaceReminders")) {
                    Handler main = new Handler(Looper.getMainLooper());
                    IO.execute(() -> {
                        try {
                            AgendaReminders.replace(app, ((Number) call.argument("generation")).longValue(),
                                Boolean.TRUE.equals(call.argument("enabled")),
                                Boolean.TRUE.equals(call.argument("accessible")), call.argument("events"));
                            main.post(() -> result.success(null));
                        } catch (Exception error) {
                            main.post(() -> result.error("reminders_failed", "Impossibile aggiornare i promemoria.", null));
                        }
                    });
                    return;
                }
                if (call.method.equals("timeZones")) {
                    List<String> zones = new ArrayList<>(ZoneId.getAvailableZoneIds());
                    java.util.Collections.sort(zones);
                    result.success(zones);
                    return;
                }
                if (call.method.equals("resolveZone")) {
                    try {
                        result.success(AgendaTimeZones.resolve(call.argument("zone"), call.argument("start"),
                            call.argument("end"), call.argument("until")));
                    } catch (RuntimeException error) {
                        result.error("invalid_local_time", "Orario inesistente o ambiguo nel fuso scelto: scegli un altro orario.", null);
                    }
                    return;
                }
                if (call.method.equals("deviceZone")) {
                    result.success(deviceZone(ZoneId.systemDefault(), Instant.now()));
                    return;
                }
                if (call.method.equals("requestCloudSync")) {
                    // Arguments are null for ordinary requests, {force: true} for a pull.
                    Handler main = new Handler(Looper.getMainLooper());
                    IO.execute(() -> {
                        try {
                            boolean asked = AgendaCloudSync.request(app, Boolean.TRUE.equals(call.argument("force")));
                            main.post(() -> result.success(asked));
                        } catch (RuntimeException error) {
                            main.post(() -> result.error("cloud_sync_failed", "Sincronizzazione non richiesta.", null));
                        }
                    });
                    return;
                }
                if (call.method.equals("scheduleBackground")) {
                    AgendaBackground.schedule(app);
                    result.success(null);
                    return;
                }
                if (call.method.equals("cancelBackground")) {
                    AgendaBackground.cancel(app);
                    result.success(null);
                    return;
                }
                if (call.method.equals("localEvents") || call.method.equals("restoreLocalEvents") || call.method.equals("copyLocalEvent")) {
                    localEvents(app, call, result);
                    return;
                }
                if (call.method.equals("seriesOccurrence")) {
                    seriesOccurrence(app, call, result);
                    return;
                }
                if (call.method.equals("cancelOccurrence")) {
                    cancelOccurrence(app, call, result);
                    return;
                }
                if (!call.method.equals("instances")) {
                    result.notImplemented();
                    return;
                }
                Number start = call.argument("start");
                Number end = call.argument("end");
                List<String> calendarIds = call.argument("calendarIds");
                String titleQuery = call.argument("titleQuery");
                if (start == null || end == null || calendarIds == null) {
                    result.error("invalid_range", "Missing range", null);
                    return;
                }
                Handler main = new Handler(Looper.getMainLooper());
                IO.execute(() -> {
                    try {
                        List<Map<String, Object>> rows =
                            instances(app, start.longValue(), end.longValue(), calendarIds, titleQuery);
                        main.post(() -> result.success(rows));
                    } catch (SecurityException denied) {
                        main.post(() -> result.error("permission_denied", "Calendar access denied", null));
                    } catch (RuntimeException error) {
                        main.post(() -> result.error("query_failed", "Calendar query failed", null));
                    }
                });
            });
    }

    /**
     * For a changed occurrence (an exception row, listed under its own bare
     * id), the plugin id of the series slot it replaces: "seriesId@originalStart".
     * Null for anything else. Deleting the exception row itself would bring
     * the original occurrence back, and series operations need the series.
     */
    private static void seriesOccurrence(Context app, io.flutter.plugin.common.MethodCall call,
                                         MethodChannel.Result result) {
        String eventId = call.argument("eventId");
        if (eventId == null) {
            result.error("invalid_arguments", "Missing event", null);
            return;
        }
        Handler main = new Handler(Looper.getMainLooper());
        IO.execute(() -> {
            try (android.database.Cursor cursor = app.getContentResolver().query(
                    CalendarContract.Events.CONTENT_URI,
                    new String[] {CalendarContract.Events.ORIGINAL_ID,
                        CalendarContract.Events.ORIGINAL_INSTANCE_TIME},
                    CalendarContract.Events._ID + " = ? AND " + CalendarContract.Events.DELETED + " = 0",
                    new String[] {eventId}, null)) {
                String value = null;
                if (cursor != null && cursor.moveToFirst() && !cursor.isNull(0) && !cursor.isNull(1)) {
                    value = cursor.getLong(0) + "@" + cursor.getLong(1);
                }
                String answer = value;
                main.post(() -> result.success(answer));
            } catch (SecurityException denied) {
                main.post(() -> result.error("permission_denied", "Calendar access denied", null));
            } catch (RuntimeException error) {
                main.post(() -> result.error("query_failed", "Calendar query failed", null));
            }
        });
    }

    /**
     * Deletes one changed occurrence the way Android's own Calendar does: the
     * exception row stays, marked canceled, so the series slot stays empty
     * and a synced calendar uploads the cancellation. Returns rows changed.
     */
    private static void cancelOccurrence(Context app, io.flutter.plugin.common.MethodCall call,
                                         MethodChannel.Result result) {
        String eventId = call.argument("eventId");
        if (eventId == null) {
            result.error("invalid_arguments", "Missing event", null);
            return;
        }
        Handler main = new Handler(Looper.getMainLooper());
        IO.execute(() -> {
            try {
                android.content.ContentValues values = new android.content.ContentValues();
                values.put(CalendarContract.Events.STATUS, CalendarContract.Events.STATUS_CANCELED);
                int changed = app.getContentResolver().update(
                    CalendarContract.Events.CONTENT_URI, values,
                    CalendarContract.Events._ID + " = ? AND "
                        + CalendarContract.Events.ORIGINAL_ID + " IS NOT NULL AND "
                        + CalendarContract.Events.DELETED + " = 0",
                    new String[] {eventId});
                main.post(() -> result.success(changed));
            } catch (SecurityException denied) {
                main.post(() -> result.error("permission_denied", "Calendar access denied", null));
            } catch (RuntimeException error) {
                main.post(() -> result.error("query_failed", "Calendar update failed", null));
            }
        });
    }

    /** Backup and restore of Todo's own calendar, off the main thread. */
    private static void localEvents(Context app, io.flutter.plugin.common.MethodCall call,
                                    MethodChannel.Result result) {
        String calendarId = call.argument("calendarId");
        List<Map<String, Object>> events = call.argument("events");
        boolean restore = call.method.equals("restoreLocalEvents");
        if (calendarId == null || (restore && events == null)) {
            result.error("invalid_arguments", "Missing calendar", null);
            return;
        }
        Handler main = new Handler(Looper.getMainLooper());
        IO.execute(() -> {
            try {
                Object value = call.method.equals("copyLocalEvent")
                    ? AgendaLocalEvents.copy(app, calendarId, call.argument("event"))
                    : restore
                    ? AgendaLocalEvents.restore(app, calendarId, events)
                    : AgendaLocalEvents.read(app, calendarId);
                main.post(() -> result.success(value));
            } catch (SecurityException denied) {
                main.post(() -> result.error("permission_denied", "Calendar access denied", null));
            } catch (RuntimeException error) {
                main.post(() -> result.error("query_failed", "Calendar operation failed", null));
            }
        });
    }

    /** Title search keeps at most this many rows; Dart orders and trims. */
    static final int MAX_SEARCH_ROWS = 200;

    static List<Map<String, Object>> instances(Context context, long start, long end,
                                               List<String> calendarIds, String titleQuery) {
        List<Map<String, Object>> rows = new ArrayList<>();
        if (calendarIds.isEmpty() || end <= start) return rows;
        ZoneId zone = ZoneId.systemDefault();
        // All-day instances are stored at UTC midnights: widen so a local-day
        // window still matches them; Dart filters by civil day afterwards.
        long queryStart = Math.min(start, utcMidnightOfLocalDay(start, zone));
        long queryEnd = Math.max(end, utcMidnightOfLocalDay(end, zone));
        Uri.Builder uri = CalendarContract.Instances.CONTENT_URI.buildUpon();
        ContentUris.appendId(uri, queryStart);
        ContentUris.appendId(uri, queryEnd);
        String placeholders = String.join(",", java.util.Collections.nCopies(calendarIds.size(), "?"));
        String selection = CalendarContract.Instances.CALENDAR_ID + " IN (" + placeholders + ")";
        List<String> args = new ArrayList<>(calendarIds);
        // Title search is matched here, not with SQL LIKE: the provider's
        // LIKE folds ASCII case only, and "attivita" must find "attività".
        String needle = titleQuery == null ? "" : fold(titleQuery.trim());
        boolean search = !needle.isEmpty();
        if (search) {
            // Cheap superset in SQL (letters that may carry an accent match
            // any one character), confirmed below on the folded title.
            selection += " AND " + CalendarContract.Instances.TITLE + " LIKE ? ESCAPE '\\'";
            args.add("%" + likePrefilter(needle) + "%");
        }
        try (Cursor cursor = context.getContentResolver().query(uri.build(), PROJECTION,
                selection, args.toArray(new String[0]),
                CalendarContract.Instances.BEGIN + " ASC")) {
            if (cursor == null) return rows;
            while (cursor.moveToNext() && (!search || rows.size() < MAX_SEARCH_ROWS)) {
                if (search && (cursor.isNull(2) || !fold(cursor.getString(2)).contains(needle))) continue;
                long eventId = cursor.getLong(0);
                long begin = cursor.getLong(5);
                long finish = cursor.isNull(6) ? begin : cursor.getLong(6);
                boolean allDay = !cursor.isNull(7) && cursor.getInt(7) == 1;
                boolean recurring = !cursor.isNull(9);
                Map<String, Object> row = new HashMap<>();
                // Same id format as the plugin, so showEventModal opens it.
                row.put("instanceId", recurring ? eventId + "@" + begin : String.valueOf(eventId));
                row.put("calendarId", cursor.getString(1));
                row.put("title", cursor.isNull(2) ? "" : cursor.getString(2));
                row.put("location", cursor.getString(3));
                row.put("links", links(cursor.getString(4)));
                row.put("start", allDay ? localMidnightOfUtcDay(begin, zone) : begin);
                row.put("end", allDay ? localMidnightOfUtcDay(finish, zone) : finish);
                row.put("allDay", allDay);
                row.put("canceled", !cursor.isNull(8)
                    && cursor.getInt(8) == CalendarContract.Events.STATUS_CANCELED);
                // Invited and never answered: Outlook's dashed events.
                row.put("unanswered", !cursor.isNull(10)
                    && cursor.getInt(10) == CalendarContract.Attendees.ATTENDEE_STATUS_INVITED);
                // Accepted, declined or tentative. Exchange ActiveSync copies
                // often report "none" (0): unknown, not unanswered.
                row.put("answered", answered(cursor.isNull(10) ? -1 : cursor.getInt(10)));
                // Accepted only: some invitations show once accepted (build 274).
                row.put("accepted", accepted(cursor.isNull(10) ? -1 : cursor.getInt(10)));
                String eventZone = cursor.getString(11);
                row.put("timeZone", eventZone);
                // Unknown counts as organizer: local events have no attendees.
                row.put("organizer", cursor.isNull(12) || cursor.getInt(12) == 1);
                // An occurrence changed on its own: still part of its series.
                row.put("changedOccurrence", !cursor.isNull(13));
                if (!allDay) row.put("eventZoneTimes", eventZoneTimes(begin, finish, eventZone, zone));
                rows.add(row);
            }
        }
        addExtendedMeetLinks(context, rows);
        return rows;
    }

    /**
     * Google keeps some Meet links outside the description: in the event's
     * extended properties (build 384). One query for the whole window, only
     * rows that mention Meet; values are reduced to the link and never logged.
     * A provider that refuses the read leaves the rows as they are.
     */
    static void addExtendedMeetLinks(Context context, List<Map<String, Object>> rows) {
        if (rows.isEmpty()) return;
        Map<String, List<Map<String, Object>>> byEvent = new HashMap<>();
        for (Map<String, Object> row : rows) {
            String id = String.valueOf(row.get("instanceId"));
            int at = id.indexOf('@');
            String eventId = at < 0 ? id : id.substring(0, at);
            byEvent.computeIfAbsent(eventId, key -> new ArrayList<>()).add(row);
        }
        List<String> ids = new ArrayList<>(byEvent.keySet());
        for (int from = 0; from < ids.size(); from += 500) {
            List<String> chunk = ids.subList(from, Math.min(ids.size(), from + 500));
            String placeholders = String.join(",", java.util.Collections.nCopies(chunk.size(), "?"));
            List<String> args = new ArrayList<>(chunk);
            args.add("%meet.google.com/%");
            try (Cursor cursor = context.getContentResolver().query(
                    CalendarContract.ExtendedProperties.CONTENT_URI,
                    new String[] {
                        CalendarContract.ExtendedProperties.EVENT_ID,
                        CalendarContract.ExtendedProperties.VALUE,
                    },
                    CalendarContract.ExtendedProperties.EVENT_ID + " IN (" + placeholders + ") AND "
                        + CalendarContract.ExtendedProperties.VALUE + " LIKE ?",
                    args.toArray(new String[0]), null)) {
                if (cursor == null) continue;
                while (cursor.moveToNext()) {
                    String link = meetLink(cursor.getString(1));
                    if (link == null) continue;
                    for (Map<String, Object> row : byEvent.getOrDefault(cursor.getString(0), List.of())) {
                        Object links = row.get("links");
                        if (links == null) {
                            row.put("links", link);
                        } else if (!links.toString().contains(link)) {
                            row.put("links", links + "\n" + link);
                        }
                    }
                }
            } catch (RuntimeException error) {
                return;
            }
        }
    }

    /** First Meet link in [text], always with https. */
    static String meetLink(String text) {
        if (text == null) return null;
        Matcher matcher = MEET.matcher(text);
        if (!matcher.find()) return null;
        String found = matcher.group();
        if (found.startsWith("http://")) return "https://" + found.substring(7);
        return found.startsWith("https://") ? found : "https://" + found;
    }

    static boolean answered(int status) {
        return status == CalendarContract.Attendees.ATTENDEE_STATUS_ACCEPTED
            || status == CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED
            || status == CalendarContract.Attendees.ATTENDEE_STATUS_TENTATIVE;
    }

    static boolean accepted(int status) {
        return status == CalendarContract.Attendees.ATTENDEE_STATUS_ACCEPTED;
    }

    /** IANA id and current UTC offset, shown in the Agenda at all times. */
    static Map<String, Object> deviceZone(ZoneId zone, Instant now) {
        Map<String, Object> value = new HashMap<>();
        value.put("id", zone.getId());
        value.put("offsetSeconds", zone.getRules().getOffset(now).getTotalSeconds());
        return value;
    }

    /**
     * "13:00–14:00" in the event's own zone when it differs in offset from the
     * device; null otherwise or when the zone id is not a valid IANA name.
     */
    static String eventZoneTimes(long begin, long end, String eventZone, ZoneId device) {
        if (eventZone == null || eventZone.isEmpty()) return null;
        ZoneId zone;
        try {
            zone = ZoneId.of(eventZone);
        } catch (RuntimeException invalid) {
            return null;
        }
        Instant start = Instant.ofEpochMilli(begin);
        if (zone.getRules().getOffset(start).equals(device.getRules().getOffset(start))) return null;
        java.time.format.DateTimeFormatter clock = java.time.format.DateTimeFormatter.ofPattern("HH:mm");
        return clock.format(start.atZone(zone)) + "–" + clock.format(Instant.ofEpochMilli(end).atZone(zone));
    }

    /**
     * LIKE pattern for a folded needle: letters that have accented forms
     * become `_` (one character), wildcards in the text stay literal.
     */
    static String likePrefilter(String needle) {
        StringBuilder out = new StringBuilder();
        for (char c : needle.toCharArray()) {
            if ("aeiouycn".indexOf(c) >= 0) out.append('_');
            else if (c == '%' || c == '_' || c == '\\') out.append('\\').append(c);
            else out.append(c);
        }
        return out.toString();
    }

    /** Lower case without accents, for title search. */
    static String fold(String text) {
        return java.text.Normalizer.normalize(text, java.text.Normalizer.Form.NFD)
            .replaceAll("\\p{M}", "")
            .toLowerCase(java.util.Locale.ROOT);
    }

    /** Only URLs, so invite bodies never cross the channel. */
    static String links(String description) {
        if (description == null || description.isEmpty()) return null;
        StringBuilder out = new StringBuilder();
        Matcher matcher = URL.matcher(description);
        while (matcher.find()) {
            String url = matcher.group();
            if (url.contains("teams.microsoft.com") || url.contains("teams.live.com")
                    || url.contains("zoom.us/") || url.contains("meet.google.com")) {
                if (out.length() > 0) out.append('\n');
                out.append(url);
            }
        }
        // A Meet code without "https://" (pasted or typed by hand).
        String meet = meetLink(description);
        if (meet != null && out.indexOf(meet) < 0) {
            if (out.length() > 0) out.append('\n');
            out.append(meet);
        }
        return out.length() == 0 ? null : out.toString();
    }

    static long utcMidnightOfLocalDay(long millis, ZoneId zone) {
        LocalDate day = Instant.ofEpochMilli(millis).atZone(zone).toLocalDate();
        return day.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli();
    }

    static long localMidnightOfUtcDay(long millis, ZoneId zone) {
        LocalDate day = Instant.ofEpochMilli(millis).atZone(ZoneOffset.UTC).toLocalDate();
        return day.atStartOfDay(zone).toInstant().toEpochMilli();
    }
}
