package dev.mirror.helper;

import dev.mirror.link.LinkMessages.HomeResult;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;

/** Remembers each start of Mirror Home. The test answers. */
final class FakeHome implements HomeScreen {
    private final List<Integer> displays = new ArrayList<>();
    private Consumer<HomeResult> answer;

    @Override
    public synchronized void open(int displayId, Consumer<HomeResult> answer) {
        displays.add(displayId);
        this.answer = answer;
    }

    synchronized List<Integer> displays() {
        return new ArrayList<>(displays);
    }

    /** Ends the last start. */
    void answer(HomeResult result) {
        Consumer<HomeResult> waiting;
        synchronized (this) {
            waiting = answer;
            answer = null;
        }
        waiting.accept(result);
    }
}
