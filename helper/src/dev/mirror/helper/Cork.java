package dev.mirror.helper;

import java.io.Closeable;
import java.io.IOException;
import java.io.OutputStream;
import java.net.Socket;

/**
 * Holds back packets that are not full, so that one message leaves in one piece.
 *
 * TLS cuts a video frame into records of 16 KB and writes each one apart. Through the cable, each
 * then arrives alone and wakes the Mac again, which was a tenth of its work while the phone scrolls.
 */
interface Cork extends Closeable {
    void set(boolean on) throws IOException;

    /** The connection itself stays open. */
    @Override
    void close();

    interface Maker {
        Cork of(Socket socket) throws IOException;
    }

    /** Writes each array to `out` with `cork` on, then takes it off, which sends the rest at once. */
    final class Stream extends OutputStream {
        private final OutputStream out;
        private final Cork cork;

        Stream(OutputStream out, Cork cork) {
            this.out = out;
            this.cork = cork;
        }

        @Override
        public void write(byte[] bytes, int offset, int count) throws IOException {
            cork.set(true);
            out.write(bytes, offset, count);
            out.flush();
            cork.set(false);
        }

        @Override
        public void write(int value) throws IOException {
            write(new byte[] {(byte) value}, 0, 1);
        }
    }
}
