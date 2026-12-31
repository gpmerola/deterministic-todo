package app.deterministic.todo.deterministic_todo;

import static org.junit.Assert.*;
import org.junit.Test;

public final class AgendaSembleCancellationsTest {
    @Test public void doubtfulCancellationAsksToCheckSemble() {
        long start = 1_800_000_000_000L;
        long end = start + 30 * 60_000;
        assertTrue(AgendaSembleCancellations.text(start, end, true).contains("non ha diritto al rimborso"));
        assertFalse(AgendaSembleCancellations.text(start, end, true).contains("Controlla"));
        assertTrue(AgendaSembleCancellations.text(start, end, false).contains("Controlla in Semble"));
        assertNotEquals(AgendaSembleCancellations.title(true), AgendaSembleCancellations.title(false));
    }
}
