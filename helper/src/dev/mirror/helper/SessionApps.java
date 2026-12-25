package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.AppEntry;
import dev.mirror.link.LinkMessages.AppIcon;
import dev.mirror.link.LinkMessages.AppList;
import dev.mirror.link.LinkMessages.AppsChanged;
import dev.mirror.link.LinkMessages.CheckUninstall;
import dev.mirror.link.LinkMessages.GetAppIcon;
import dev.mirror.link.LinkMessages.LaunchApp;
import dev.mirror.link.LinkMessages.LaunchResult;
import dev.mirror.link.LinkMessages.TaskOutcome;
import dev.mirror.link.LinkMessages.UninstallApp;
import dev.mirror.link.LinkMessages.UninstallResult;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.Consumer;
import java.util.function.Supplier;

/**
 * Serves installed apps, icons, and app launches for Mac Home on one session.
 *
 * Calls return at once: list and launch run on workers.commands, icons on workers.pictures so
 * pings and input never stall behind icon decoding.
 */
final class SessionApps {
    static final int MOST_APPS = 1_000;
    static final int MOST_JOBS = 64;

    private final AppCatalog apps;
    private final TaskWorkers workers;
    private final Consumer<Runnable> beforeCovering;
    private final Consumer<List<LinkMessage>> answer;
    private final AtomicInteger waiting = new AtomicInteger();
    private volatile int displayId = -1;
    private volatile boolean ended;
    private Runnable stopWatching = () -> {};

    SessionApps(AppCatalog apps, TaskWorkers workers, Consumer<Runnable> beforeCovering,
            Consumer<List<LinkMessage>> answer) {
        this.apps = apps;
        this.workers = workers;
        this.beforeCovering = beforeCovering;
        this.answer = answer;
    }

    private interface Job {
        List<LinkMessage> run();
    }

    private interface Problem {
        LinkMessage of(TaskOutcome outcome, String detail);
    }

    void open(int id) {
        displayId = id;
        workers.commands.execute(() -> {
            if (ended) return;
            SessionScreen.guarded("No watch for app changes", () ->
                stopWatching = apps.watch(() -> {
                    if (!ended) answer.accept(List.of(new AppsChanged()));
                }));
        });
    }

    void end() {
        if (ended) return;
        ended = true;
        workers.commands.execute(() -> {
            SessionScreen.guarded("Still watching apps", stopWatching::run);
            stopWatching = () -> {};
        });
    }

    void list(long request) {
        run(false, () -> listed(request),
            (outcome, detail) -> new AppList(request, outcome, 0, detail, 0));
    }

    void icon(GetAppIcon message) {
        if (!AppCatalog.isValidComponent(message.component) || !AppCatalog.isValidProfile(message.profile)) {
            answer.accept(List.of(new AppIcon(message.request, message.component, message.profile, new byte[0], 0)));
            return;
        }
        run(true, () -> {
            AppCatalog.Icon found = apps.icon(message.component, (int) message.profile);
            return List.of(new AppIcon(message.request, message.component, message.profile,
                found.png, found.startColor));
        }, (outcome, detail) -> new AppIcon(message.request, message.component, message.profile, new byte[0], 0));
    }

    void launch(LaunchApp message) {
        if (!AppCatalog.isValidComponent(message.component) || !AppCatalog.isValidProfile(message.profile)) {
            answer.accept(List.of(new LaunchResult(message.request, TaskOutcome.FAILED,
                "LaunchApp does not hold a valid component and profile.")));
            return;
        }
        int id = displayId;
        if (id < 0) {
            answer.accept(List.of(new LaunchResult(message.request, TaskOutcome.NOT_ON_DISPLAY,
                "The session has no display yet.")));
            return;
        }
        beforeCovering.accept(() -> run(false, () -> {
            apps.launch(id, message.component, (int) message.profile);
            return List.of(new LaunchResult(message.request, TaskOutcome.DONE, ""));
        }, (outcome, detail) -> new LaunchResult(message.request, outcome, detail)));
    }

    void checkUninstall(CheckUninstall message) {
        uninstall(message.request, message.component, message.profile, () ->
            apps.canUninstall(message.component, (int) message.profile)
                ? new UninstallResult(message.request, TaskOutcome.DONE, "")
                : new UninstallResult(message.request, TaskOutcome.FAILED, "This app cannot be uninstalled."));
    }

    /** The user has confirmed it on the Mac. */
    void uninstall(UninstallApp message) {
        uninstall(message.request, message.component, message.profile, () -> {
            apps.uninstall(message.component, (int) message.profile);
            return new UninstallResult(message.request, TaskOutcome.DONE, "");
        });
    }

    private void uninstall(long request, String component, long profile, Supplier<LinkMessage> work) {
        if (!AppCatalog.isValidComponent(component) || !AppCatalog.isValidProfile(profile)) {
            answer.accept(List.of(new UninstallResult(request, TaskOutcome.FAILED, "The message does not hold a valid component and profile.")));
            return;
        }
        run(false, () -> List.of(work.get()), (outcome, detail) -> new UninstallResult(request, outcome, detail));
    }

    private List<LinkMessage> listed(long request) {
        List<AppCatalog.Entry> found = apps.list();
        int count = Math.min(found.size(), MOST_APPS);
        List<LinkMessage> messages = new ArrayList<>(count + 1);
        for (int i = 0; i < count; i++) {
            AppCatalog.Entry entry = found.get(i);
            messages.add(new AppEntry(request, entry.component, entry.profile,
                SessionTasks.shorten(entry.label), entry.iconHash, entry.paused, entry.work));
        }
        messages.add(new AppList(request, TaskOutcome.DONE, count, "", apps.iconCorner()));
        return messages;
    }

    private void run(boolean picture, Job job, Problem problem) {
        if (waiting.incrementAndGet() > MOST_JOBS) {
            waiting.decrementAndGet();
            answer.accept(List.of(problem.of(TaskOutcome.FAILED, "More than " + MOST_JOBS + " requests wait.")));
            return;
        }
        (picture ? workers.pictures : workers.commands).execute(() -> {
            List<LinkMessage> result;
            try {
                result = ended ? List.of() : job.run();
            } catch (UnsupportedOperationException e) {
                result = List.of(problem.of(TaskOutcome.NOT_SUPPORTED, SessionTasks.detail(e)));
            } catch (RuntimeException | OutOfMemoryError | StackOverflowError e) {
                Trace.log("An app request failed", e);
                result = List.of(problem.of(TaskOutcome.FAILED, SessionTasks.detail(e)));
            } finally {
                waiting.decrementAndGet();
            }
            if (!result.isEmpty()) answer.accept(result);
        });
    }
}
