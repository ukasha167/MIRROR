package dev.mirror.helper;

import android.system.ErrnoException;
import android.system.Os;
import android.system.OsConstants;
import android.system.StructPollfd;
import java.io.FileDescriptor;
import java.util.List;

/**
 * Waits for a touch on the phone's own screens. A touch from the Mac does not pass here. It learns that a
 * finger is there and not where: nothing is read from the device.
 */
final class TouchWait {
    private final FileDescriptor[] files;
    /** Closing it wakes the thread. Null when it is closed. */
    private FileDescriptor alarm;

    /** Calls touched once, on its own thread. The result ends the wait, and does nothing after a touch. */
    static Runnable start(List<String> paths, Runnable touched) throws ErrnoException {
        TouchWait wait = new TouchWait(paths);
        Threads.start("touch", () -> {
            if (wait.run()) touched.run();
        });
        return wait::stop;
    }

    private TouchWait(List<String> paths) throws ErrnoException {
        files = new FileDescriptor[paths.size() + 1];
        FileDescriptor[] pipe = Os.pipe();
        files[paths.size()] = pipe[0];
        alarm = pipe[1];
        try {
            for (int i = 0; i < paths.size(); i++) files[i] = Os.open(paths.get(i), OsConstants.O_RDONLY | OsConstants.O_CLOEXEC, 0);
        } catch (ErrnoException e) {
            stop();
            closeFiles();
            throw e;
        }
    }

    /** True after a touch, false after stop(). */
    private boolean run() {
        StructPollfd[] waits = new StructPollfd[files.length];
        for (int i = 0; i < files.length; i++) {
            waits[i] = new StructPollfd();
            waits[i].fd = files[i];
            waits[i].events = (short) OsConstants.POLLIN;
        }
        try {
            while (Os.poll(waits, -1) == 0) { }
            boolean isTouched = false;
            for (int i = 0; i < files.length - 1; i++) isTouched |= (waits[i].revents & OsConstants.POLLIN) != 0;
            return isTouched && waits[files.length - 1].revents == 0;
        } catch (ErrnoException e) {
            Trace.log("No news about touches", e);
            return false;
        } finally {
            stop();
            closeFiles();
        }
    }

    private synchronized void stop() {
        if (alarm != null) close(alarm);
        alarm = null;
    }

    private void closeFiles() {
        for (FileDescriptor file : files) if (file != null) close(file);
    }

    private static void close(FileDescriptor file) {
        try {
            Os.close(file);
        } catch (ErrnoException e) {
            // Nothing is left to do.
        }
    }
}
