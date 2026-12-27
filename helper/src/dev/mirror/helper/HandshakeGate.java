package dev.mirror.helper;

import java.net.InetAddress;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Limits connections that have not yet proven to be the paired Mac.
 *
 * A newcomer never waits for a place: it ends the oldest unfinished handshake. That one belongs to
 * the newcomer's own address when that address has all the places it may have, otherwise to the
 * address with the most places. So a stranger who fills the places loses them to the Mac, and one
 * address that opens connections all the time ends only its own.
 */
final class HandshakeGate {
    static final int LIMIT = 8;
    static final int LIMIT_PER_ADDRESS = 6;

    interface Guest {
        /** Ends the connection. Never blocks. The guest's own thread calls leave() soon after. */
        void abort();
    }

    /** The oldest first. */
    private final Map<Guest, InetAddress> guests = new LinkedHashMap<>();
    /** Ended guests whose threads still run. */
    private int leaving;

    /**
     * Takes a place. False when the connection must be closed instead: too many ended ones have
     * not left yet. So there are never more than twice LIMIT guests, each with one thread.
     */
    synchronized boolean enter(InetAddress remote, Guest guest) {
        if (isFull(remote)) {
            if (leaving >= LIMIT) return false;
            Guest oldest = oldest(count(remote) >= LIMIT_PER_ADDRESS ? remote : fullest());
            guests.remove(oldest);
            leaving++;
            oldest.abort();
        }
        guests.put(guest, remote);
        return true;
    }

    /** True when a newcomer from this address would end another handshake. */
    synchronized boolean isFull(InetAddress remote) {
        return guests.size() >= LIMIT || count(remote) >= LIMIT_PER_ADDRESS;
    }

    /** Every guest that enter() let in calls this once. */
    synchronized void leave(Guest guest) {
        if (guests.remove(guest) != null) return;
        if (leaving == 0) throw new IllegalStateException("leave() without enter()");
        leaving--;
    }

    /** How many ended guests still run. For tests. */
    synchronized int leaving() { return leaving; }

    private int count(InetAddress remote) {
        int count = 0;
        for (InetAddress each : guests.values()) if (each.equals(remote)) count++;
        return count;
    }

    /** The address with the most places. Of several, the one that has waited longest. */
    private InetAddress fullest() {
        Map<InetAddress, Integer> places = new HashMap<>();
        for (InetAddress each : guests.values()) places.merge(each, 1, Integer::sum);
        InetAddress fullest = null;
        for (InetAddress each : guests.values()) {
            if (fullest == null || places.get(each) > places.get(fullest)) fullest = each;
        }
        return fullest;
    }

    private Guest oldest(InetAddress remote) {
        for (Map.Entry<Guest, InetAddress> each : guests.entrySet()) {
            if (each.getValue().equals(remote)) return each.getKey();
        }
        throw new AssertionError("no guest from an address that has places");
    }
}
