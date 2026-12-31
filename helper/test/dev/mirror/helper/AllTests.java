package dev.mirror.helper;

import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Runs every static method without parameters of the classes below. Exits with 1 after a failure.
 * Four classes run at a time, because most tests wait. The tests of one class run one after the other.
 */
public final class AllTests {
    private static final Class<?>[] CLASSES = {
        RuleTest.class, FilesTest.class, ScrcpyTest.class, QueueTest.class, SessionTest.class, PauseTest.class,
        HomeTest.class, TasksTest.class, ConnectionTest.class, DisplayTest.class, CorkTest.class, PhoneChecksTest.class, LookTest.class, ScreenTest.class,
        SoundTest.class, AppsTest.class, KeyboardTest.class, KeysTest.class, BackTest.class, TransferTest.class,
        TransferLinkTest.class, ShareTest.class, QuickSettingsTest.class, ContinuityTest.class, MacCallTest.class, AnnouncerTest.class,
        MacPageTest.class,
    };

    public static void main(String[] args) throws Exception {
        ExecutorService runners = Executors.newFixedThreadPool(4);
        for (Class<?> tests : CLASSES) {
            runners.execute(() -> run(tests));
        }
        runners.shutdown();
        boolean isDone = runners.awaitTermination(3, TimeUnit.MINUTES);
        if (!isDone) System.out.println("FAILED the tests did not end within 3 minutes");
        System.out.println(PASSED + " passed, " + FAILED + " failed");
        System.exit(isDone && FAILED.get() == 0 ? 0 : 1);
    }

    private static final AtomicInteger PASSED = new AtomicInteger();
    private static final AtomicInteger FAILED = new AtomicInteger();

    private static void run(Class<?> tests) {
        for (Method test : tests.getDeclaredMethods()) {
            if (test.isSynthetic() || test.getParameterCount() > 0 || !java.lang.reflect.Modifier.isPublic(test.getModifiers())) continue;
            try {
                test.invoke(null);
                PASSED.incrementAndGet();
            } catch (InvocationTargetException | IllegalAccessException e) {
                FAILED.incrementAndGet();
                synchronized (AllTests.class) {
                    System.out.println("FAILED " + tests.getSimpleName() + "." + test.getName());
                    (e.getCause() == null ? e : e.getCause()).printStackTrace(System.out);
                }
            }
        }
    }
}
