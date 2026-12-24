package dev.mirror.helper;

import dev.mirror.link.LinkMessages.HomeResult;
import java.util.function.Consumer;

/** Opens Mirror Home, the launcher in Mirror's Android app. */
interface HomeScreen {
    /** Returns at once. The answer comes later, once, on another thread. */
    void open(int displayId, Consumer<HomeResult> answer);
}
