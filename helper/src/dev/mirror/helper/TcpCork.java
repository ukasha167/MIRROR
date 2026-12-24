package dev.mirror.helper;

import android.os.ParcelFileDescriptor;
import android.system.ErrnoException;
import android.system.Os;
import android.system.OsConstants;
import java.io.IOException;
import java.net.Socket;

/** Linux's TCP_CORK. Full packets still leave at once, so nothing waits longer on Wi-Fi. */
final class TcpCork implements Cork {
    /** From linux/tcp.h. OsConstants does not have it. */
    private static final int TCP_CORK = 3;

    /** A second descriptor of the same socket. Kept, because the system closes one that nobody holds. */
    private final ParcelFileDescriptor socket;
    private boolean closed;

    TcpCork(Socket socket) {
        this.socket = ParcelFileDescriptor.fromSocket(socket);
    }

    @Override
    public synchronized void set(boolean on) throws IOException {
        // The writing thread may be a moment behind the end of the connection.
        if (closed) throw new IOException("The connection is closed.");
        try {
            Os.setsockoptInt(socket.getFileDescriptor(), OsConstants.IPPROTO_TCP, TCP_CORK, on ? 1 : 0);
        } catch (ErrnoException e) {
            throw new IOException("Could not set TCP_CORK", e);
        }
    }

    @Override
    public synchronized void close() {
        closed = true;
        try {
            socket.close();
        } catch (IOException e) {
            // Nothing is left to do.
        }
    }
}
