package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.GetTaskPicture;
import dev.mirror.link.LinkMessages.TaskAction;
import dev.mirror.link.LinkMessages.TaskCommand;
import dev.mirror.link.LinkMessages.TaskInfo;
import dev.mirror.link.LinkMessages.TaskList;
import dev.mirror.link.LinkMessages.TaskOutcome;
import dev.mirror.link.LinkMessages.TaskPicture;
import dev.mirror.link.LinkMessages.TaskResult;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.Consumer;
import java.util.function.IntConsumer;

/**
 * The apps for the App Switcher: those on one session's display, and those used on the phone's own screen.
 *
 * Another program may have a display of its own. So each job reads the lists again, and does something with
 * a task only if it is in one of them at that moment.
 *
 * Calls return at once: the work runs on TaskWorkers, without the session's lock.
 *
 * An app may hold a picture that does not fit in memory, or one nested too deep. So these two Errors are
 * caught as well: on a thread of its own each would end the helper, and with it every session.
 */
final class SessionTasks {
    /** More than one window can show at a glance. */
    static final int MOST_APPS = 50;
    /** Android remembers every app of the last weeks. */
    static final int MOST_FROM_PHONE = 20;
    /** Jobs that may wait. The Mac asks for one picture at a time, so more is a mistake. */
    static final int MOST_JOBS = 32;
    /** Home and an app that starts wait this long for a picture of what they cover, and no longer. */
    static final long PICTURE_MS = 250;
    /** The display of an ended session waits this long for its apps to leave. */
    static final long LEAVE_MS = 1_000;
    private static final int LONGEST_LABEL = 100;
    private static final byte[] NONE = {};

    private final AppTasks tasks;
    private final TaskWorkers workers;
    private final Timers timers;
    private final Consumer<List<LinkMessage>> answer;
    private final AtomicInteger waiting = new AtomicInteger();
    private volatile int displayId = -1;
    private final IntConsumer beforeHere;
    private volatile boolean ended;

    /** answer runs on a worker, once for each request. beforeHere runs just before a task comes to this display. */
    SessionTasks(AppTasks tasks, TaskWorkers workers, Timers timers, Consumer<List<LinkMessage>> answer, IntConsumer beforeHere) {
        this.beforeHere = beforeHere;
        this.tasks = tasks;
        this.workers = workers;
        this.timers = timers;
        this.answer = answer;
    }

    private interface Job {
        List<LinkMessage> run();
    }

    private interface Problem {
        LinkMessage of(TaskOutcome outcome, String detail);
    }

    /** The display exists. */
    void open(int id) {
        displayId = id;
    }

    void list(long request) {
        run(false, () -> listed(request), (outcome, detail) -> new TaskList(request, outcome, 0, detail));
    }

    /** An app without a picture gets an answer with an empty one. */
    void picture(GetTaskPicture message) {
        run(true, () -> List.of(pictured(message)),
            (outcome, detail) -> new TaskResult(message.request, message.task, outcome, detail));
    }

    void command(TaskCommand message) {
        run(false, () -> {
            AppTasks.App app = find(message.task);
            if (app == null) return List.of(elsewhere(message.request, message.task));
            if (message.action == TaskAction.END) {
                tasks.end(app.task);
            } else if (!isHere(app)) {
                takePictures();
                beforeHere.accept(app.task);
                tasks.bringHere(app.task, displayId);
            } else {
                if (!app.visible) takePictures();
                tasks.bringToFront(app.task);
            }
            return List.of(new TaskResult(message.request, message.task, TaskOutcome.DONE, ""));
        }, (outcome, detail) -> new TaskResult(message.request, message.task, outcome, detail));
    }

    /**
     * Takes a picture of what is visible, then runs next, which covers it. Android has a picture of a
     * hidden app only if someone took it before. next must not block, and does not run after the end.
     */
    void beforeCovering(Runnable next) {
        first(PICTURE_MS, this::takePictures, () -> {
            if (!ended) next.run();
        });
    }

    /**
     * The session ends. Android would move the apps of a closing display to the front of the phone's own
     * screen. They go to its background instead, and keep running. Then closeDisplay runs. It must not block.
     */
    void end(Runnable closeDisplay) {
        ended = true;
        first(LEAVE_MS, () -> {
            for (AppTasks.App app : apps()) each("An app stays on a display that closes", () -> tasks.sendToPhone(app.task, displayId));
        }, closeDisplay);
    }

    /** Runs work on a worker, then next. After limitMs next runs without waiting any longer. */
    private void first(long limitMs, Runnable work, Runnable next) {
        if (displayId < 0) {
            next.run();
            return;
        }
        AtomicBoolean started = new AtomicBoolean();
        Runnable once = () -> {
            if (started.compareAndSet(false, true)) next.run();
        };
        Timers.Timer limit = timers.after(limitMs, once);
        workers.commands.execute(() -> {
            try {
                if (!started.get()) work.run();
            } catch (RuntimeException | OutOfMemoryError | StackOverflowError e) {
                Trace.log("The apps on a display stay as they are", e);
            } finally {
                limit.cancel();
                once.run();
            }
        });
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
                result = List.of(problem.of(TaskOutcome.NOT_SUPPORTED, detail(e)));
            } catch (RuntimeException | OutOfMemoryError | StackOverflowError e) {
                Trace.log("A task request failed", e);
                result = List.of(problem.of(TaskOutcome.FAILED, detail(e)));
            } finally {
                waiting.decrementAndGet();
            }
            if (!result.isEmpty()) answer.accept(result);
        });
    }

    private List<LinkMessage> listed(long request) {
        List<AppTasks.App> apps = apps();
        takePictures(apps);
        List<LinkMessage> result = new ArrayList<>();
        List<AppTasks.App> all = new ArrayList<>(apps.subList(0, Math.min(apps.size(), MOST_APPS - MOST_FROM_PHONE)));
        List<AppTasks.App> phone = onPhone();
        all.addAll(phone.subList(0, Math.min(phone.size(), MOST_FROM_PHONE)));
        // Stays in order where nothing differs.
        all.sort(Comparator.comparing((AppTasks.App app) -> !app.visible).thenComparing(app -> -app.used));
        for (AppTasks.App app : all) {
            // Android loads a picture to answer this. For the many apps of the phone that takes too long.
            boolean hasPicture = phone.contains(app) || tasks.hasPicture(app.task);
            result.add(new TaskInfo(request, app.task, app.packageName, shorten(tasks.label(app.packageName)), app.visible, hasPicture));
        }
        result.add(new TaskList(request, TaskOutcome.DONE, result.size(), ""));
        return result;
    }

    private LinkMessage pictured(GetTaskPicture message) {
        AppTasks.App app = find(message.task);
        if (app == null) return elsewhere(message.request, message.task);
        SmallPicture picture = tasks.picture(app.task);
        byte[] icon = tasks.icon(app.packageName);
        if (picture == null) return new TaskPicture(message.request, message.task, 0, 0, NONE, icon);
        return new TaskPicture(message.request, message.task, picture.width, picture.height, picture.jpeg, icon);
    }

    private void takePictures(List<AppTasks.App> apps) {
        for (AppTasks.App app : apps) {
            if (app.visible) each("No picture of a visible app", () -> tasks.takePicture(app.task));
        }
    }

    /** One app that Android refuses must not stop the rest. A call that does not exist does. */
    private static void each(String problem, Runnable work) {
        try {
            work.run();
        } catch (UnsupportedOperationException e) {
            throw e;
        } catch (RuntimeException | OutOfMemoryError | StackOverflowError e) {
            Trace.log(problem, e);
        }
    }

    private void takePictures() {
        takePictures(apps());
    }

    private List<AppTasks.App> apps() {
        return displayId < 0 ? List.of() : tasks.on(displayId);
    }

    /** An older Android without this call still has the apps of the display. */
    private List<AppTasks.App> onPhone() {
        if (displayId < 0) return List.of();
        try {
            return tasks.onPhone();
        } catch (RuntimeException e) {
            Trace.log("No apps from the phone's own screen", e);
            return List.of();
        }
    }

    /** Null when the task is neither on this display nor one of the phone's own screen. */
    private AppTasks.App find(long task) {
        for (AppTasks.App app : apps()) if (app.task == task) return app;
        for (AppTasks.App app : onPhone()) if (app.task == task) return app;
        return null;
    }

    private boolean isHere(AppTasks.App wanted) {
        for (AppTasks.App app : apps()) if (app.task == wanted.task) return true;
        return false;
    }

    private static LinkMessage elsewhere(long request, long task) {
        return new TaskResult(request, task, TaskOutcome.NOT_ON_DISPLAY, "Task " + task + " is not on this session's display or the phone's screen.");
    }

    static String detail(Throwable e) {
        String text = e.getMessage();
        return ControlConnection.shorten(text == null ? e.getClass().getSimpleName() : text);
    }

    static String shorten(String label) {
        if (label.length() <= LONGEST_LABEL) return label;
        // An emoji is two chars, and half of one is not text.
        int end = Character.isHighSurrogate(label.charAt(LONGEST_LABEL - 1)) ? LONGEST_LABEL - 1 : LONGEST_LABEL;
        return label.substring(0, end);
    }
}
