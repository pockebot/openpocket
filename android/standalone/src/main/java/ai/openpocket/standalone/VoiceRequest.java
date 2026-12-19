package ai.openpocket.standalone;

/** Activity-local, one-shot permission to start a spoken goal. Never restored from a Bundle. */
final class VoiceRequest {
    private static final long RECOGNIZE_MS = 90_000, RESUME_MS = 3_000;
    private int sequence, pending;
    private long started, received;
    private boolean automatic;
    private String transcript;
    private long planner;

    // Only the low 16 bits are available to Activity.startActivityForResult.
    // Do not recycle identifiers during this Activity's lifetime.
    int begin(boolean run, long plannerVersion, long now) {
        cancel();
        if (sequence >= 64000) throw new IllegalStateException();
        pending = 1000 + ++sequence;
        automatic = run;
        started = now;
        planner = plannerVersion;
        return pending;
    }

    boolean waitingFor(int code) { return pending != 0 && code == pending; }

    boolean receive(int code, String text, long now) {
        if (!waitingFor(code)) return false;
        pending = 0;
        if (text == null || text.trim().isEmpty() || text.length() > 240
                || now < started || now - started >= RECOGNIZE_MS) {
            cancel();
            return false;
        }
        if (automatic && text.length() <= 120) {
            transcript = text;
            received = now;
        }
        return true;
    }

    boolean awaitingFocus() { return transcript != null; }

    boolean consume(boolean resumed, boolean focused, String currentText, long plannerVersion, long now) {
        if (transcript == null) return false;
        if (planner != plannerVersion || !transcript.equals(currentText)
                || now < received || now - received >= RESUME_MS) {
            cancel();
            return false;
        }
        if (!resumed || !focused) return false;
        cancel();
        return true;
    }

    void cancel() {
        pending = 0;
        automatic = false;
        transcript = null;
    }
}
