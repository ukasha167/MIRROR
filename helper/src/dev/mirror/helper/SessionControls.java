package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.QuickControl;
import dev.mirror.link.LinkMessages.QuickSettingsState;
import dev.mirror.link.LinkMessages.SetQuickSetting;
import java.util.EnumMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Executor;
import java.util.function.Consumer;

/**
 * Handles quick settings reads and writes for one session on a worker thread, coalescing rapid
 * slider drags so only the latest requested value per control runs. It reads after the last change, because a
 * reading takes longer than a change and would hold up the slider.
 */
final class SessionControls {
    private final PhoneControls controls;
    private final Executor worker;
    private final Consumer<List<LinkMessage>> send;
    private final Map<QuickControl, Integer> pending = new EnumMap<>(QuickControl.class);
    private boolean wantsRead;
    private boolean scheduled;
    private boolean ended;

    SessionControls(PhoneControls controls, Executor worker, Consumer<List<LinkMessage>> send) {
        this.controls = controls;
        this.worker = worker;
        this.send = send;
    }

    synchronized void refresh() {
        if (ended) return;
        wantsRead = true;
        schedule();
    }

    synchronized void set(SetQuickSetting command) {
        if (ended) return;
        pending.put(command.control, command.value);
        wantsRead = true;
        schedule();
    }

    synchronized void end() {
        ended = true;
        pending.clear();
        wantsRead = false;
    }

    private void schedule() {
        if (scheduled) return;
        scheduled = true;
        worker.execute(this::drain);
    }

    private void drain() {
        while (true) {
            Map<QuickControl, Integer> batch;
            boolean shouldRead;
            synchronized (this) {
                if (ended || (pending.isEmpty() && !wantsRead)) {
                    scheduled = false;
                    return;
                }
                batch = new EnumMap<>(QuickControl.class);
                batch.putAll(pending);
                pending.clear();
                shouldRead = false;
                if (batch.isEmpty()) {
                    shouldRead = true;
                    wantsRead = false;
                }
            }
            for (Map.Entry<QuickControl, Integer> entry : batch.entrySet()) {
                try {
                    controls.set(entry.getKey(), entry.getValue());
                } catch (RuntimeException e) {
                    Trace.log("Could not set " + entry.getKey(), e);
                }
            }
            if (shouldRead) {
                try {
                    QuickSettingsState state = controls.read();
                    if (!ended && state != null) send.accept(List.of(state));
                } catch (RuntimeException e) {
                    Trace.log("Could not read quick settings", e);
                }
            }
        }
    }
}
