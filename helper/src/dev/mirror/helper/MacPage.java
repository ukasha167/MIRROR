package dev.mirror.helper;

import dev.mirror.link.LinkMessages.EndReason;
import dev.mirror.link.LinkMessages.PhoneForgets;
import dev.mirror.link.MacChannel;
import java.net.InetAddress;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.Executor;
import java.util.function.Function;

/**
 * What the app on the phone shows about the Mac, and what its user does with it. The app learns a change once. It gets
 * nothing while nothing changes.
 */
final class MacPage {
    /** The app's side. Every call may block and may throw a RuntimeException. */
    interface App {
        /** Call it once, first. */
        void listen(Events events);

        void state(String name, int reach, int sessions);

        void moved(SharedFile file, boolean toPhone, boolean inDownload);
    }

    interface Events {
        /** An update of the app or Android's need for memory ended it. */
        void appDied();

        void look();

        /** False when no Mac takes it now. */
        boolean give(String text, List<SharedFile> files, Function<UUID, SharePhone.Source> open);

        /** False when the file is gone too. */
        boolean giveAgain(SharedFile file, boolean inDownload);

        void disconnect();

        void forget();
    }

    /** Tells whether the Mac answers in the network. */
    interface Nearby {
        void remember(InetAddress mac);

        boolean isNear();
    }

    /** What the user may do to the sessions and the pairing. */
    interface Owner {
        int sessions();

        void endSessions(EndReason reason);

        /** Deletes the keys and ends this process, after the last messages. */
        void forget();
    }

    /** A change of network takes a moment, and the app should not blink. */
    static final long QUIET_MS = 3_000;
    /** An update ends the app a moment before the new one can start. */
    static final long APP_RESTART_MS = 2_000;

    private final App app;
    private final Share share;
    private final Nearby nearby;
    private final Executor worker;
    private final Timers timers;
    private final Set<ControlLink> links = new LinkedHashSet<>();
    private volatile Owner owner;
    /** The connection whose Mac takes what the phone gives. */
    private volatile ControlLink giver;
    private volatile String name = "";
    /** Only used on the worker. */
    private boolean isNear;
    private String told = "";

    /** app is null where there is none, as in most tests. */
    MacPage(App app, Share share, Nearby nearby, Executor worker, Timers timers) {
        this.app = app;
        this.share = share;
        this.nearby = nearby;
        this.worker = worker;
        this.timers = timers;
    }

    static MacPage none() {
        return new MacPage(null, Share.none(), null, Runnable::run, null);
    }

    void start(Owner owner) {
        this.owner = owner;
        run("The app does not hear about the Mac", () -> app.listen(new Hand()));
    }

    // The Mac

    void connected(ControlLink link, InetAddress mac) {
        synchronized (links) {
            links.add(link);
        }
        run("The Mac's place stays unknown", () -> {
            isNear = true;
            if (mac != null && !mac.isLoopbackAddress()) nearby.remember(mac);
            tell(false);
        });
    }

    void named(ControlLink link, String name) {
        this.name = name;
        giver = link;
        changed();
    }

    void lost(ControlLink link) {
        if (giver == link) giver = null;
        synchronized (links) {
            links.remove(link);
        }
        if (app != null) timers.after(QUIET_MS, this::changed);
    }

    /** The app has started, or its user looks at it. It knows nothing yet. */
    void appRuns() {
        run("No look for the Mac", () -> {
            if (!isConnected()) isNear = nearby.isNear();
            tell(true);
        });
    }

    /** A session began or ended. */
    void changed() {
        run("The app has an old state", () -> tell(false));
    }

    void moved(SharedFile file, boolean toPhone, boolean inDownload) {
        run("A file is missing in the app's list", () -> app.moved(file, toPhone, inDownload));
    }

    private boolean isConnected() {
        synchronized (links) {
            return !links.isEmpty();
        }
    }

    private void tell(boolean always) {
        Owner known = owner;
        if (known == null) return;
        int reach = isConnected() ? MacChannel.CONNECTED : isNear ? MacChannel.NEARBY : MacChannel.AWAY;
        int sessions = known.sessions();
        String state = reach + " " + sessions + " " + name;
        if (!always && state.equals(told)) return;
        // Not before the call: an app that did not hear it has to hear it the next time.
        app.state(name, reach, sessions);
        told = state;
    }

    private void run(String problem, SessionScreen.Work work) {
        if (app != null) worker.execute(() -> SessionScreen.guarded(problem, work));
    }

    /** What the user does in the app. */
    private final class Hand implements Events {
        @Override
        public void appDied() {
            // Without a Mac this waits for appRuns, so that nothing starts the app too often.
            timers.after(APP_RESTART_MS, () -> run("The app has no state after its restart", () -> {
                if (isConnected()) tell(true);
            }));
        }

        @Override
        public void look() {
            appRuns();
        }

        @Override
        public boolean give(String text, List<SharedFile> files, Function<UUID, SharePhone.Source> open) {
            ControlLink link = giver;
            if (link == null) return false;
            share.give(link, text, files, open);
            return true;
        }

        @Override
        public boolean giveAgain(SharedFile file, boolean inDownload) {
            ControlLink link = giver;
            SharePhone.Source source = share.files.again(file, inDownload);
            if (link == null || source == null) return false;
            share.give(link, "", List.of(file), id -> source);
            return true;
        }

        @Override
        public void disconnect() {
            run("The sessions stay", () -> owner.endSessions(EndReason.STOPPED_ON_PHONE));
        }

        @Override
        public void forget() {
            run("The pairing stays", () -> {
                owner.endSessions(EndReason.STOPPED_ON_PHONE);
                ControlLink link = giver;
                if (link != null) link.send(new PhoneForgets());
                owner.forget();
            });
        }
    }
}
