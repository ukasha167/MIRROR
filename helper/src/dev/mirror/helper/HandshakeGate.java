package dev.mirror.helper;

import java.net.InetAddress;
import java.util.HashMap;
import java.util.Map;

/**
 * Limits connections that have not yet proven to be the paired Mac.
 *
 * One address gets fewer places than there are, so a single stranger who holds connections open
 * cannot keep the Mac out.
 */
final class HandshakeGate {
    static final int LIMIT = 8;
    static final int LIMIT_PER_ADDRESS = 6;

    private final Map<InetAddress, Integer> places = new HashMap<>();
    private int count;

    /** Takes a place. False when the connection must be closed instead. */
    synchronized boolean enter(InetAddress remote) {
        int own = places.getOrDefault(remote, 0);
        if (count >= LIMIT || own >= LIMIT_PER_ADDRESS) return false;
        places.put(remote, own + 1);
        count++;
        return true;
    }

    /** Gives back a place that enter() granted. */
    synchronized void leave(InetAddress remote) {
        Integer own = places.get(remote);
        if (own == null) throw new IllegalStateException("leave() without enter()");
        if (own == 1) places.remove(remote);
        else places.put(remote, own - 1);
        count--;
    }
}
