package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.OpenSession;
import dev.mirror.link.LinkMessages.VideoCodec;
import java.util.UUID;

/** An OpenSession message whose values are checked. */
final class SessionRequest {
    static final int LOWEST_BIT_RATE = 2_000_000;
    static final int HIGHEST_BIT_RATE = 24_000_000;

    final UUID id;
    final int width;
    final int height;
    final int dpi;
    final int maxFps;
    final boolean systemBars;
    final VideoCodec videoCodec;
    final int bitRate;
    final AudioCodec audioCodec;
    /** Empty: open no app. */
    final String startApp;

    private SessionRequest(OpenSession message) {
        id = message.session;
        width = message.width;
        height = message.height;
        dpi = message.dpi;
        maxFps = message.maxFps;
        systemBars = message.systemBars;
        videoCodec = message.videoCodec;
        bitRate = clampBitRate(message.bitRate);
        audioCodec = message.audioCodec;
        startApp = message.startApp;
    }

    /** Throws IllegalArgumentException with a text for the Mac. */
    static SessionRequest of(OpenSession message) {
        checkDisplay("OpenSession", message.width, message.height, message.dpi);
        check("OpenSession", "maxFps", message.maxFps, 1, 240);
        if (message.session.getMostSignificantBits() == 0 && message.session.getLeastSignificantBits() == 0) {
            throw new IllegalArgumentException("OpenSession has an id of zeros. Expected a random one.");
        }
        if (!message.startApp.isEmpty() && !PackageName.isValid(message.startApp)) {
            throw new IllegalArgumentException("OpenSession has a startApp that is not a package name.");
        }
        return new SessionRequest(message);
    }

    /** Throws IllegalArgumentException with a text for the Mac. */
    static void checkDisplay(String message, int width, int height, int dpi) {
        check(message, "width", width, 64, 8192);
        check(message, "height", height, 64, 8192);
        check(message, "dpi", dpi, 72, 1000);
    }

    static int clampBitRate(long bitsPerSecond) {
        return (int) Math.max(LOWEST_BIT_RATE, Math.min(HIGHEST_BIT_RATE, bitsPerSecond));
    }

    private static void check(String message, String field, int value, int smallest, int largest) {
        if (value < smallest || value > largest) {
            throw new IllegalArgumentException(message + " has " + value + " in field " + field + ". Expected "
                + smallest + " to " + largest + ".");
        }
    }
}
