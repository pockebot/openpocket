package ai.openpocket.standalone;

public final class VoiceRequestTest {
    private static int count;
    private static void expect(boolean ok) {
        if (!ok) throw new AssertionError("voice check " + (count + 1));
        count++;
    }
    public static void main(String[] args) {
        VoiceRequest voice = new VoiceRequest();
        String goal = "请用计算器算二十加五";
        for (boolean resumeFirst : new boolean[]{true,false}) {
            int id = voice.begin(true, 4, 100);
            expect(voice.waitingFor(id));
            expect(!voice.receive(id + 1, goal, 102));
            expect(voice.receive(id, goal, 180));
            expect(!voice.receive(id, "28+44", 181));
            expect(!voice.consume(resumeFirst, !resumeFirst, goal, 4, 185));
            expect(voice.consume(true, true, goal, 4, 190));
            expect(!voice.consume(true, true, goal, 4, 191));
        }
        for (String refused : new String[]{null, "", "   ", "x".repeat(241)}) {
            int id = voice.begin(true, 3, 100);
            expect(!voice.receive(id, refused, 103));
            expect(!voice.waitingFor(id) && !voice.awaitingFocus());
        }
        for (boolean auto : new boolean[]{true,false}) {
            int id = voice.begin(auto, 1, 20);
            expect(voice.receive(id, auto ? "x".repeat(121) : goal, 200));
            expect(!voice.awaitingFocus());
        }
        int old = voice.begin(true, 2, 1);
        int current = voice.begin(false, 2, 3);
        expect(!voice.receive(old, goal, 5) && voice.waitingFor(current));
        expect(voice.receive(current, goal, 6) && !voice.awaitingFocus());
        for (long time : new long[]{99, 90100, 99999}) {
            int id = voice.begin(true, 4, 100);
            expect(!voice.receive(id, goal, time));
            expect(!voice.awaitingFocus());
        }
        for (int i=0; i<5; ++i) {
            int id = voice.begin(true, 8, 100);
            expect(voice.receive(id, goal, 200));
            if (i == 0) voice.cancel();
            expect(!voice.consume(true, true, i == 1 ? "1+1" : goal, i == 2 ? 9 : 8,
                    i == 3 ? 3200 : i == 4 ? 199 : 210));
            expect(!voice.consume(true, true, goal, 8, 215));
        }
        System.out.println("PASS: " + count + " voice lifecycle checks");
    }
}
