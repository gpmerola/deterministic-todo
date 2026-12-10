package app.deterministic.todo.deterministic_todo;

import static org.junit.Assert.*;
import org.junit.Test;

public final class AgendaRemindersTest {
    @Test public void lateNewEventsDoNotCreateRetroactiveNotifications() {
        assertFalse(AgendaReminders.shouldKeep(100, 200, 150, 150, false));
        assertTrue(AgendaReminders.shouldKeep(100, 200, 50, 50, false));
    }
    @Test public void refreshKeepsAnAlreadyScheduledDueAlarm() {
        assertTrue(AgendaReminders.shouldKeep(100, 200, 150, 150, true));
        assertFalse(AgendaReminders.shouldKeep(100, 200, 200, 200, true));
        assertFalse(AgendaReminders.shouldKeep(100, 200, 250, 250, true));
    }
    @Test public void providerBatchWaitsThirtySecondsAndAtMostTwoMinutes() {
        assertEquals(30_000, AgendaReminderJob.CHANGE_QUIET_MS);
        assertEquals(120_000, AgendaReminderJob.CHANGE_MAX_DELAY_MS);
        assertTrue(AgendaReminderJob.CHANGE_QUIET_MS < AgendaReminderJob.CHANGE_MAX_DELAY_MS);
        assertTrue(AgendaReminders.GRACE_CAP_MS > AgendaReminderJob.CHANGE_MAX_DELAY_MS);
    }
    @Test public void jobQueuedByAnOlderBuildIsReplaced() {
        assertFalse(AgendaReminderJob.current(1_000, 5_000));
        assertFalse(AgendaReminderJob.current(30_000, 5_000));
        assertTrue(AgendaReminderJob.current(30_000, 120_000));
    }
    @Test public void reminderThatFellDueDuringTheBatchIsKept() {
        long now = 1_000_000;
        // Event created 31 min before it starts; the batch ran 90 s later.
        long since = AgendaReminders.notBefore(now, now - AgendaReminderJob.CHANGE_MAX_DELAY_MS);
        long at = now - 60_000, start = at + 1_800_000;
        assertTrue(AgendaReminders.shouldKeep(at, start, now, since, false));
        // Without a batch the same plan would drop it as retroactive.
        assertFalse(AgendaReminders.shouldKeep(at, start, now, AgendaReminders.notBefore(now, now), false));
        // Still no reminder for an event already due before the batch window.
        assertFalse(AgendaReminders.shouldKeep(since - 1, start, now, since, false));
    }
    @Test public void staleHintsCannotWidenTheWindow() {
        long now = 10_000_000;
        assertEquals(now - AgendaReminders.GRACE_CAP_MS, AgendaReminders.notBefore(now, 0));
        assertEquals(now, AgendaReminders.notBefore(now, now + 5_000));
    }
    @Test public void onlyAPlanBegunAfterTheBatchConsumesIt() {
        assertTrue(AgendaReminders.consumes(100, 100));
        assertTrue(AgendaReminders.consumes(100, 150));
        assertFalse(AgendaReminders.consumes(150, 100));
        assertTrue(AgendaReminders.consumes(Long.MIN_VALUE, 0));
    }
}
