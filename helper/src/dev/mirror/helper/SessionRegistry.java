package dev.mirror.helper;

import dev.mirror.link.LinkMessages.EndReason;
import dev.mirror.link.LinkMessages.ErrorCode;
import java.util.ArrayList;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

/** The sessions this helper holds, by id. */
final class SessionRegistry {
    static final int LIMIT = 8;

    private final ConcurrentHashMap<UUID, Session> sessions = new ConcurrentHashMap<>();
    private final Timers timers;
    private final Child.Starter starter;
    private final PhoneParts phone;
    private final TaskWorkers workers;
    private boolean stopping;

    SessionRegistry(Timers timers, Child.Starter starter, PhoneParts phone, TaskWorkers workers) {
        this.timers = timers;
        this.starter = starter;
        this.phone = phone;
        this.workers = workers;
    }

    /** What the Mac and the apps give each other without a session. */
    Share share() {
        return phone.share;
    }

    /** Notifications, media, calls and Live Updates without a session. */
    Continuity continuity() {
        return phone.continuity;
    }

    /** What the phone's app shows. */
    MacPage page() {
        return phone.page;
    }

    /** Resumes the session with this id or starts it. Null when it cannot, and then the link has failed. */
    synchronized Session open(SessionRequest request, ControlLink link) {
        if (stopping) {
            link.fail(ErrorCode.HELPER_STOPPING, "The helper stops.");
            return null;
        }
        Session held = sessions.get(request.id);
        if (held != null && held.resume(link)) return held;
        // An ended session may still be on its way out of the map.
        if (held != null) sessions.remove(request.id, held);
        if (sessions.size() >= LIMIT) {
            link.fail(ErrorCode.TOO_MANY_SESSIONS, "The helper holds " + LIMIT + " sessions and no more.");
            return null;
        }
        Session session = new Session(request, timers, phone, workers,
            ended -> {
                sessions.remove(ended.request.id, ended);
                phone.page.changed();
            });
        sessions.put(request.id, session);
        phone.page.changed();
        session.start(starter, link);
        return session;
    }

    /** Null when no session has this id. */
    Session find(UUID id) {
        return sessions.get(id);
    }

    int count() {
        return sessions.size();
    }

    /** Ends every session and accepts no more. */
    void stop() {
        synchronized (this) {
            stopping = true;
        }
        endAll(EndReason.HELPER_STOPPING);
    }

    void endAll(EndReason reason) {
        for (Session session : new ArrayList<>(sessions.values())) session.end(reason);
    }
}
