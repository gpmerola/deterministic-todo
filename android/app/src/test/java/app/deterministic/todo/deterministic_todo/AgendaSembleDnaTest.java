package app.deterministic.todo.deterministic_todo;

import static org.junit.Assert.*;
import org.junit.Test;

public final class AgendaSembleDnaTest {
    @Test public void asksFromTheEndOfTheVisitAndNotMuchLater() {
        long end = 1_800_000_000_000L;
        assertFalse(AgendaSembleDna.due(end, end - 1));
        assertTrue(AgendaSembleDna.due(end, end));
        assertTrue(AgendaSembleDna.due(end, end + AgendaSembleDna.LATE - 1));
        assertFalse(AgendaSembleDna.due(end, end + AgendaSembleDna.LATE));
    }
    @Test public void theAnswerSaysHowToTakeItBack() {
        assertEquals("DNA? Visita delle 10:00", AgendaSembleDna.title("10:00", false));
        assertTrue(AgendaSembleDna.text(false).contains("scarta se è venuto"));
        assertEquals("Segnata DNA, visita delle 10:00", AgendaSembleDna.title("10:00", true));
        assertEquals("Tocca per annullare", AgendaSembleDna.text(true));
    }
}
