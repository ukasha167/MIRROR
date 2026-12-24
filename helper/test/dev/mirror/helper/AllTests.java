package dev.mirror.helper;

import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;

/** Runs every static method without parameters of the classes below. Exits with 1 after a failure. */
public final class AllTests {
    private static final Class<?>[] CLASSES = {
        RuleTest.class, FilesTest.class, ScrcpyTest.class, QueueTest.class, SessionTest.class, PauseTest.class,
        HomeTest.class, TasksTest.class, ConnectionTest.class, CorkTest.class, PhoneChecksTest.class,
    };

    public static void main(String[] args) throws Exception {
        int passed = 0;
        int failed = 0;
        for (Class<?> tests : CLASSES) {
            for (Method test : tests.getDeclaredMethods()) {
                if (test.isSynthetic() || test.getParameterCount() > 0 || !java.lang.reflect.Modifier.isPublic(test.getModifiers())) continue;
                try {
                    test.invoke(null);
                    passed++;
                } catch (InvocationTargetException e) {
                    failed++;
                    System.out.println("FAILED " + tests.getSimpleName() + "." + test.getName());
                    e.getCause().printStackTrace(System.out);
                }
            }
        }
        System.out.println(passed + " passed, " + failed + " failed");
        System.exit(failed == 0 ? 0 : 1);
    }
}
