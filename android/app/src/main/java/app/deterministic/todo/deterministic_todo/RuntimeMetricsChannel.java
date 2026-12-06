package app.deterministic.todo.deterministic_todo;

import android.app.ActivityManager;
import android.app.ApplicationExitInfo;
import android.content.Context;
import android.os.Build;
import android.os.Debug;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

public final class RuntimeMetricsChannel {
    private RuntimeMetricsChannel() {}

    public static void register(Context context, FlutterEngine engine) {
        final Context app = context.getApplicationContext();
        new MethodChannel(
            engine.getDartExecutor().getBinaryMessenger(),
            "app.deterministic.todo/runtime_metrics"
        ).setMethodCallHandler((call, result) -> {
            if ("lastExitReason".equals(call.method)) {
                result.success(lastExit(app));
                return;
            }
            if (!"memorySnapshot".equals(call.method)) {
                result.notImplemented();
                return;
            }
            Debug.MemoryInfo info = new Debug.MemoryInfo();
            Debug.getMemoryInfo(info);
            Map<String, String> stats = info.getMemoryStats();
            Map<String, Integer> values = new HashMap<>();
            values.put("total_pss_kb", info.getTotalPss());
            values.put("java_heap_kb", parseKilobytes(stats.get("summary.java-heap")));
            values.put("native_heap_kb", parseKilobytes(stats.get("summary.native-heap")));
            values.put("graphics_kb", parseKilobytes(stats.get("summary.graphics")));
            result.success(values);
        });
    }

    /**
     * Reason and time of the previous process exit. The system description and
     * the trace stream are deliberately not read. Null before Android 11 or
     * when the system keeps no record.
     */
    private static Map<String, Object> lastExit(Context context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null;
        try {
            ActivityManager manager =
                (ActivityManager) context.getSystemService(Context.ACTIVITY_SERVICE);
            if (manager == null) return null;
            List<ApplicationExitInfo> exits =
                manager.getHistoricalProcessExitReasons(context.getPackageName(), 0, 1);
            if (exits.isEmpty()) return null;
            ApplicationExitInfo exit = exits.get(0);
            Map<String, Object> values = new HashMap<>();
            values.put("reason", exitReasonName(exit.getReason()));
            values.put("timestamp", exit.getTimestamp());
            values.put("status", exit.getStatus());
            return values;
        } catch (RuntimeException ignored) {
            return null;
        }
    }

    /** Stable identifiers shared with lib/services/last_exit.dart. */
    static String exitReasonName(int reason) {
        switch (reason) {
            case 1: return "exit_self";
            case 2: return "signaled";
            case 3: return "low_memory";
            case 4: return "crash";
            case 5: return "crash_native";
            case 6: return "anr";
            case 7: return "initialization_failure";
            case 8: return "permission_change";
            case 9: return "excessive_resource_usage";
            case 10: return "user_requested";
            case 11: return "user_stopped";
            case 12: return "dependency_died";
            case 13: return "other";
            case 14: return "freezer";
            case 15: return "package_state_change";
            case 16: return "package_updated";
            default: return "unknown";
        }
    }

    private static int parseKilobytes(String value) {
        if (value == null) return 0;
        try {
            return Integer.parseInt(value);
        } catch (NumberFormatException ignored) {
            return 0;
        }
    }
}
