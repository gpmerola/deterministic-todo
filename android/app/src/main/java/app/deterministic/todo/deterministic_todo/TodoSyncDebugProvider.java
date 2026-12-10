package app.deterministic.todo.deterministic_todo;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** DUMP-protected, content-free summary of the Flutter Todo sync journal. */
public final class TodoSyncDebugProvider extends ContentProvider {
    @Override public boolean onCreate() { return true; }

    @Override public Cursor query(Uri uri, String[] projection, String selection,
                                  String[] selectionArgs, String sortOrder) {
        if (getContext() != null && "timeline".equals(uri.getLastPathSegment())) {
            return timeline();
        }
        if (getContext() == null || !"status".equals(uri.getLastPathSegment())) {
            throw new IllegalArgumentException("Supported paths: /status, /timeline");
        }
        Map<String, Object> values = readStatus();
        String[] columns = projection == null
            ? values.keySet().toArray(new String[0]) : projection;
        MatrixCursor cursor = new MatrixCursor(columns, 1);
        Object[] row = new Object[columns.length];
        for (int i = 0; i < columns.length; i++) {
            if (!values.containsKey(columns[i])) {
                throw new IllegalArgumentException("Unknown column: " + columns[i]);
            }
            row[i] = values.get(columns[i]);
        }
        cursor.addRow(row);
        return cursor;
    }

    private Map<String, Object> readStatus() {
        JSONObject lastStarted = null;
        JSONObject lastProgress = null;
        JSONObject lastCancelled = null;
        JSONObject lastRealtime = null;
        JSONObject lastCompleted = null;
        JSONObject lastFailed = null;
        JSONObject lastRecovered = null;
        JSONObject lastRealtimeProblem = null;
        JSONObject lastLatency = null;
        JSONObject lastResumeCheck = null;
        List<File> files = new ArrayList<>();
        collectDiagnosticFiles(getContext().getFilesDir(), files);
        File dataRoot = getContext().getFilesDir().getParentFile();
        if (dataRoot != null) {
            collectDiagnosticFiles(new File(dataRoot, "app_flutter"), files);
        }
        files.sort(Comparator.comparingLong(File::lastModified));
        for (File file : files) {
            try (BufferedReader reader = new BufferedReader(new FileReader(file))) {
                String line;
                while ((line = reader.readLine()) != null) {
                    JSONObject event = new JSONObject(line);
                    String name = event.optString("event");
                    if ("sync_started".equals(name)) lastStarted = newer(lastStarted, event);
                    if ("sync_progress".equals(name)) lastProgress = newer(lastProgress, event);
                    if ("sync_cancelled".equals(name)) lastCancelled = newer(lastCancelled, event);
                    if ("realtime_status".equals(name)) lastRealtime = newer(lastRealtime, event);
                    if ("sync_completed".equals(name)) lastCompleted = newer(lastCompleted, event);
                    if ("sync_failed".equals(name)) lastFailed = newer(lastFailed, event);
                    if ("sync_recovered".equals(name)) lastRecovered = newer(lastRecovered, event);
                    if ("resume_check".equals(name)) lastResumeCheck = newer(lastResumeCheck, event);
                    if ("remote_change_latency".equals(name)
                        && (event.optInt("count") > 0 || event.optInt("reopen_count") > 0))
                        lastLatency = newer(lastLatency, event);
                    if ("realtime_status".equals(name)
                        && !"subscribed".equals(event.optString("status"))) {
                        lastRealtimeProblem = newer(lastRealtimeProblem, event);
                    }
                }
            } catch (Exception ignored) {
                // A partially rotated line must not make the shell status unavailable.
            }
        }

        LinkedHashMap<String, Object> values = new LinkedHashMap<>();
        JSONObject ended = lastCompleted;
        if (lastFailed != null) ended = newer(ended, lastFailed);
        if (lastCancelled != null) ended = newer(ended, lastCancelled);
        boolean unfinished = TodoSyncTimeline.unfinished(
            timestamp(lastStarted), timestamp(lastCompleted), timestamp(lastFailed), timestamp(lastCancelled));
        JSONObject active = unfinished ? lastStarted : null;
        if (active != null && lastProgress != null
            && lastProgress.optString("session").equals(active.optString("session"))
            && lastProgress.optInt("cycle_id") == active.optInt("cycle_id")) active = lastProgress;
        values.put("state", unfinished ? "unfinished" : syncState(lastCompleted, lastFailed, lastRecovered));
        put(values, "active_started_at", unfinished ? lastStarted : null, "timestamp");
        put(values, "active_stage", active, "sync_stage");
        put(values, "active_pending", active, "pending");
        put(values, "active_remote_rows", active, "remote_rows");
        put(values, "last_success_request_count", lastCompleted, "request_count");
        put(values, "last_success_network_ms", lastCompleted, "network_ms");
        put(values, "last_success_comparison_ms", lastCompleted, "comparison_ms");
        put(values, "last_success_purge_ms", lastCompleted, "purge_ms");
        put(values, "last_success_duration_ms", lastCompleted, "duration_ms");
        put(values, "last_success_remote_rows", lastCompleted, "remote_rows");
        put(values, "last_success_pending", lastCompleted, "pending");
        put(values, "last_success_conflicts", lastCompleted, "conflicts");
        put(values, "last_success_pull_all", lastCompleted, "pull_all");
        put(values, "last_success_pull_pages", lastCompleted, "pull_pages");
        put(values, "last_success_pulled_rows", lastCompleted, "pulled_rows");
        put(values, "last_success_build", lastCompleted, "build");
        put(values, "last_realtime_event_at", lastRealtime, "timestamp");
        put(values, "current_realtime_status", lastRealtime, "status");
        put(values, "last_success_at", lastCompleted, "timestamp");
        put(values, "last_success_cycle", lastCompleted, "cycle_id");
        put(values, "last_failure_at", lastFailed, "timestamp");
        put(values, "last_failure_cycle", lastFailed, "cycle_id");
        put(values, "last_failure_stage", lastFailed, "sync_stage");
        put(values, "last_failure_pull_table", lastFailed, "pull_table");
        put(values, "last_failure_pull_pages", lastFailed, "pull_pages");
        put(values, "last_failure_pulled_rows", lastFailed, "pulled_rows");
        put(values, "last_error_class", lastFailed, "error_class");
        put(values, "last_error_type", lastFailed, "error_type");
        put(values, "last_error_code", lastFailed, "error_code");
        put(values, "last_network_state", lastFailed, "network_state");
        put(values, "last_auth_state", lastFailed, "auth_state");
        put(values, "last_pending", unfinished ? active : ended, "pending");
        put(values, "last_failure_pending", lastFailed, "pending");
        put(values, "last_retry_at", lastFailed, "retry_at");
        put(values, "last_recovered_at", lastRecovered, "timestamp");
        put(values, "last_recovered_failures", lastRecovered, "recovered_failures");
        put(values, "last_realtime_problem_at", lastRealtimeProblem, "timestamp");
        put(values, "last_realtime_status", lastRealtimeProblem, "status");
        put(values, "remote_latency_at", lastLatency, "timestamp");
        put(values, "remote_latency_path", lastLatency, "path");
        put(values, "remote_latency_count", lastLatency, "count");
        put(values, "remote_latency_median_ms", lastLatency, "median_ms");
        put(values, "remote_latency_max_ms", lastLatency, "max_ms");
        put(values, "remote_latency_ignored", lastLatency, "ignored");
        put(values, "remote_latency_reopen_count", lastLatency, "reopen_count");
        put(values, "remote_latency_reopen_median_ms", lastLatency, "reopen_median_ms");
        put(values, "resume_check_at", lastResumeCheck, "timestamp");
        put(values, "resume_check_first_ms", lastResumeCheck, "first_ms");
        put(values, "resume_check_total_ms", lastResumeCheck, "total_ms");
        put(values, "resume_check_realtime", lastResumeCheck, "realtime");
        long[] apks = DownloadedApkCleanup.usage(DownloadedApkCleanup.directory(getContext()));
        android.content.SharedPreferences cleanup = DownloadedApkCleanup.prefs(getContext());
        values.put("downloaded_apk_files", apks[0]);
        values.put("downloaded_apk_bytes", apks[1]);
        values.put("apk_cleanup_last_at", cleanup.contains("last_at") ? cleanup.getLong("last_at", 0) : null);
        values.put("apk_cleanup_last_deleted_files", cleanup.contains("last_at") ? cleanup.getInt("last_deleted_files", 0) : null);
        values.put("apk_cleanup_last_deleted_bytes", cleanup.contains("last_at") ? cleanup.getLong("last_deleted_bytes", 0) : null);
        values.put("apk_cleanup_total_deleted_bytes", cleanup.getLong("total_deleted_bytes", 0));
        android.content.SharedPreferences agenda = AgendaBackground.debugPrefs(getContext());
        values.put("agenda_bg_last_retry_cause", agenda.getString("last_retry_cause", null));
        values.put("agenda_bg_last_retry_reason", agenda.getString("last_retry_reason", null));
        values.put("agenda_bg_last_retry_at", agenda.contains("last_retry_at") ? agenda.getLong("last_retry_at", 0) : null);
        values.put("agenda_bg_retries", agenda.getInt("retries", 0));
        values.put("agenda_bg_joined_runs", agenda.getInt("joined_runs", 0));
        StringBuilder causes = new StringBuilder();
        for (Map.Entry<String, ?> entry : new java.util.TreeMap<>(agenda.getAll()).entrySet()) {
            if (!entry.getKey().startsWith("cause_count:")) continue;
            if (causes.length() > 0) causes.append(' ');
            causes.append(entry.getKey().substring("cause_count:".length())).append('=').append(entry.getValue());
        }
        values.put("agenda_bg_retry_causes", causes.length() == 0 ? null : causes.toString());
        android.content.SharedPreferences cloud = AgendaCloudSync.prefs(getContext());
        values.put("agenda_cloud_sync_last_at", cloud.contains("last_at") ? cloud.getLong("last_at", 0) : null);
        values.put("agenda_cloud_sync_last_result", cloud.getString("last_result", null));
        values.put("agenda_cloud_sync_requested", cloud.getInt("requested", 0));
        values.put("agenda_cloud_sync_throttled", cloud.getInt("throttled", 0));
        return values;
    }

    /** Timeline columns: timings and states only, never content (build 345). */
    private static final String[] TIMELINE = {
        "timestamp", "event", "cycle_id", "pull_all", "sync_stage", "request_count",
        "network_ms", "duration_ms", "remote_rows", "pending", "status", "error_class",
        "network_state", "first_ms", "total_ms", "realtime", "reopen_count", "reopen_median_ms",
        "pulled", "pushed", "available", "pull_skipped",
    };

    /** The last 200 sync, live-channel and reopening events, oldest first. */
    private Cursor timeline() {
        List<File> files = new ArrayList<>();
        collectDiagnosticFiles(getContext().getFilesDir(), files);
        File dataRoot = getContext().getFilesDir().getParentFile();
        if (dataRoot != null) collectDiagnosticFiles(new File(dataRoot, "app_flutter"), files);
        List<JSONObject> events = new ArrayList<>();
        for (File file : files) {
            try (BufferedReader reader = new BufferedReader(new FileReader(file))) {
                String line;
                while ((line = reader.readLine()) != null) {
                    JSONObject event = new JSONObject(line);
                    String name = event.optString("event");
                    if (name.startsWith("sync_") || name.equals("realtime_status")
                        || name.equals("resume_check") || name.equals("remote_change_latency")
                        || name.equals("preference_sync")) {
                        events.add(event);
                    }
                }
            } catch (Exception ignored) {
                // A partial line is skipped.
            }
        }
        events.sort(Comparator.comparing(event -> event.optString("timestamp")));
        MatrixCursor cursor = new MatrixCursor(TIMELINE);
        for (JSONObject event : events.subList(Math.max(0, events.size() - 200), events.size())) {
            Object[] row = new Object[TIMELINE.length];
            for (int i = 0; i < TIMELINE.length; i++) {
                Object value = event.opt(TIMELINE[i]);
                row[i] = value == JSONObject.NULL ? null : value;
            }
            cursor.addRow(row);
        }
        return cursor;
    }

    private void collectDiagnosticFiles(File directory, List<File> target) {
        File[] children = directory.listFiles();
        if (children == null) return;
        for (File child : children) {
            if (child.isDirectory()) {
                collectDiagnosticFiles(child, target);
            } else if (child.getName().startsWith("diagnostics")
                && child.getName().contains(".jsonl")) {
                target.add(child);
            }
        }
    }

    private static String timestamp(JSONObject event) {
        return event == null ? null : event.optString("timestamp");
    }

    private static JSONObject newer(JSONObject current, JSONObject candidate) {
        if (current == null) return candidate;
        return candidate.optString("timestamp").compareTo(current.optString("timestamp")) > 0
            ? candidate : current;
    }

    private static String syncState(JSONObject success, JSONObject failure,
                                    JSONObject recovery) {
        if (failure == null) return success == null ? "unknown" : "healthy";
        String failedAt = failure.optString("timestamp");
        if (recovery != null && recovery.optString("timestamp").compareTo(failedAt) > 0) {
            return "recovered";
        }
        if (success != null && success.optString("timestamp").compareTo(failedAt) > 0) {
            return "healthy";
        }
        return "error";
    }

    private static void put(Map<String, Object> values, String column,
                            JSONObject event, String field) {
        Object value = event == null ? null : event.opt(field);
        values.put(column, value == JSONObject.NULL ? null : value);
    }

    @Override public String getType(Uri uri) {
        return "vnd.android.cursor.item/vnd.deterministic.todo.sync-status";
    }
    @Override public Uri insert(Uri uri, ContentValues values) { throw readOnly(); }
    @Override public int delete(Uri uri, String selection, String[] selectionArgs) {
        throw readOnly();
    }
    @Override public int update(Uri uri, ContentValues values, String selection,
                                String[] selectionArgs) { throw readOnly(); }
    private UnsupportedOperationException readOnly() {
        return new UnsupportedOperationException("Todo sync diagnostics are read-only");
    }
}
