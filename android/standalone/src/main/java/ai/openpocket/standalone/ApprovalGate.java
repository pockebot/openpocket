package ai.openpocket.standalone;

/** All times use monotonic elapsed realtime; widget colors and button titles are never authority. */
final class ApprovalGate {
    static final long MAX_AGE_MS=300_000L;
    static final long IDLE_MS=90_000L;
    static final long REVIEW_MS=500L;
    private long readyAt=Long.MAX_VALUE;

    static long deadline(long started,long lastInput) {
        return Math.min(started+MAX_AGE_MS,lastInput+IDLE_MS);
    }

    static boolean expired(long deadline,long now) { return now>=deadline; }

    void pageChanged(boolean more,long now) {
        readyAt=more?Long.MAX_VALUE:now+REVIEW_MS;
    }

    boolean allows(boolean more,long deadline,long now) {
        return !more && now>=readyAt && !expired(deadline,now);
    }
}
