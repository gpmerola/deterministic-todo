package app.deterministic.todo.deterministic_todo;

import static org.junit.Assert.assertEquals;

import org.junit.Test;

public class RuntimeMetricsChannelTest {
    @Test
    public void exitReasonsUseStableNames() {
        // android.app.ApplicationExitInfo constants (API 30–34).
        assertEquals("unknown", RuntimeMetricsChannel.exitReasonName(0));
        assertEquals("exit_self", RuntimeMetricsChannel.exitReasonName(1));
        assertEquals("low_memory", RuntimeMetricsChannel.exitReasonName(3));
        assertEquals("crash", RuntimeMetricsChannel.exitReasonName(4));
        assertEquals("crash_native", RuntimeMetricsChannel.exitReasonName(5));
        assertEquals("anr", RuntimeMetricsChannel.exitReasonName(6));
        assertEquals("user_requested", RuntimeMetricsChannel.exitReasonName(10));
        assertEquals("package_updated", RuntimeMetricsChannel.exitReasonName(16));
        assertEquals("unknown", RuntimeMetricsChannel.exitReasonName(99));
    }
}
