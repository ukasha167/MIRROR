package dev.mirror.helper;

import java.net.Socket;
import java.util.ArrayList;
import java.util.List;

/** Remembers what happened to the cork of each connection that asked for one. */
final class FakeCork implements Cork {
    static final class Maker implements Cork.Maker {
        final List<FakeCork> made = new ArrayList<>();

        @Override
        public synchronized Cork of(Socket socket) {
            FakeCork cork = new FakeCork();
            made.add(cork);
            return cork;
        }
    }

    /** "+" for on, "-" for off, "x" for closed. */
    private final StringBuffer steps = new StringBuffer();

    String steps() {
        return steps.toString();
    }

    @Override
    public void set(boolean on) {
        steps.append(on ? '+' : '-');
    }

    @Override
    public void close() {
        steps.append('x');
    }
}
