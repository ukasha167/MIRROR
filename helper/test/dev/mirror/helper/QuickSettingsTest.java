package dev.mirror.helper;

import dev.mirror.link.LinkMessages.ErrorCode;
import dev.mirror.link.LinkMessages.Failure;
import dev.mirror.link.LinkMessages.GetQuickSettings;
import dev.mirror.link.LinkMessages.QuickControl;
import dev.mirror.link.LinkMessages.QuickSettingsState;
import dev.mirror.link.LinkMessages.SetQuickSetting;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;

/** Tests for quick settings parsing, validation, coalescing and protocol handling. */
public final class QuickSettingsTest {
    private QuickSettingsTest() {}

    public static void parsingCoversEveryControl() {
        Check.equal(PhoneControls.ON, QuickSettingsText.wifiEnabled("Wi-Fi is enabled\nWifi is connected to \"Net\""));
        Check.equal(PhoneControls.OFF, QuickSettingsText.wifiEnabled("Wi-Fi is disabled"));
        Check.equal(PhoneControls.ON, QuickSettingsText.wifiEnabled("Wifi is enabled\nWifi scanning is always available"));
        Check.equal(PhoneControls.OFF, QuickSettingsText.wifiEnabled("Wifi is disabled\nWifi scanning is only available"));
        Check.equal(PhoneControls.UNKNOWN, QuickSettingsText.wifiEnabled("unexpected"));
        Check.equal(PhoneControls.UNKNOWN, QuickSettingsText.wifiEnabled("Wifi is connected to \"Wifi is enabled\""));

        Check.equal(50, QuickSettingsText.sliderPercent("50.0\n"));
        Check.equal(81, QuickSettingsText.sliderPercent("80.98721"));
        Check.equal(PhoneControls.UNKNOWN, QuickSettingsText.sliderPercent("NaN"));
        Check.equal(PhoneControls.UNKNOWN, QuickSettingsText.sliderPercent("Error: no unit"));

        Check.equal(PhoneControls.OFF, QuickSettingsText.flag("0\n"));
        Check.equal(PhoneControls.ON, QuickSettingsText.flag("1\n"));
        Check.equal(PhoneControls.ON, QuickSettingsText.flag("2"));
        Check.equal(PhoneControls.UNKNOWN, QuickSettingsText.flag("null"));
        Check.equal(PhoneControls.UNKNOWN, QuickSettingsText.flag("-1"));

        Check.equal(0, QuickSettingsText.brightnessPercent("0"));
        Check.equal(50, QuickSettingsText.brightnessPercent("128"));
        Check.equal(100, QuickSettingsText.brightnessPercent("255"));
        Check.equal(PhoneControls.UNKNOWN, QuickSettingsText.brightnessPercent("300"));
        Check.equal(0, QuickSettingsText.brightnessRaw(0));
        Check.equal(128, QuickSettingsText.brightnessRaw(50));
        Check.equal(255, QuickSettingsText.brightnessRaw(100));

        String vol = "[v] will get volume\n[v] volume is 15 in range [0..25]\n";
        Check.equal(60, QuickSettingsText.volumePercent(vol));
        Check.equal(PhoneControls.UNKNOWN, QuickSettingsText.volumePercent("no range here"));
        Check.equal(15, QuickSettingsText.volumeStep(60, 0, 25));
        Check.equal(0, QuickSettingsText.volumeStep(0, 0, 25));
        Check.equal(25, QuickSettingsText.volumeStep(100, 0, 25));
    }

    public static void validationRejectsOutOfRangeValues() {
        Check.equal(null, QuickSettingsText.problem(QuickControl.WIFI, 0));
        Check.equal(null, QuickSettingsText.problem(QuickControl.FLASHLIGHT, 1));
        Check.isTrue(QuickSettingsText.problem(QuickControl.WIFI, 2) != null, "toggle > 1 rejected");
        Check.isTrue(QuickSettingsText.problem(QuickControl.BLUETOOTH, 255) != null, "toggle 255 rejected");
        Check.equal(null, QuickSettingsText.problem(QuickControl.BRIGHTNESS, 0));
        Check.equal(null, QuickSettingsText.problem(QuickControl.VOLUME, 100));
        Check.isTrue(QuickSettingsText.problem(QuickControl.BRIGHTNESS, 101) != null, "slider > 100 rejected");
        Check.isTrue(QuickSettingsText.problem(QuickControl.VOLUME, 255) != null, "slider 255 rejected");
    }

    public static void rapidSliderChangesCoalesceToTheLatestValue() {
        FakeControls fake = new FakeControls();
        ArrayDeque<Runnable> jobs = new ArrayDeque<>();
        List<QuickSettingsState> sent = new ArrayList<>();
        SessionControls controls = new SessionControls(fake, jobs::add, list -> {
            for (var message : list) if (message instanceof QuickSettingsState) sent.add((QuickSettingsState) message);
        });
        controls.set(new SetQuickSetting(QuickControl.BRIGHTNESS, 20));
        controls.set(new SetQuickSetting(QuickControl.BRIGHTNESS, 50));
        controls.set(new SetQuickSetting(QuickControl.BRIGHTNESS, 80));
        controls.set(new SetQuickSetting(QuickControl.WIFI, 1));
        while (!jobs.isEmpty()) jobs.remove().run();
        Check.equal(List.of("WIFI=1", "BRIGHTNESS=80"), fake.writes);
        Check.equal(1, sent.size());
        Check.equal(80, sent.get(0).brightness);
        Check.equal(1, sent.get(0).wifi);
    }

    public static void aChangeDuringAnotherGoesBeforeTheReading() {
        FakeControls fake = new FakeControls();
        ArrayDeque<Runnable> jobs = new ArrayDeque<>();
        List<QuickSettingsState> sent = new ArrayList<>();
        SessionControls[] controls = new SessionControls[1];
        controls[0] = new SessionControls(fake, jobs::add, list -> {
            for (var message : list) if (message instanceof QuickSettingsState) sent.add((QuickSettingsState) message);
        });
        fake.onWrite = () -> {
            if (fake.writes.size() < 3) controls[0].set(new SetQuickSetting(QuickControl.VOLUME, fake.writes.size() * 30));
        };
        controls[0].set(new SetQuickSetting(QuickControl.VOLUME, 10));
        while (!jobs.isEmpty()) jobs.remove().run();
        Check.equal(List.of("VOLUME=10", "VOLUME=30", "VOLUME=60"), fake.writes);
        Check.equal(1, sent.size());
        Check.equal(60, sent.get(0).volume);
    }

    public static void controlConnectionServesQuickSettingsAndRejectsBadValues() throws Exception {
        FakeControls fake = new FakeControls();
        FakeTimers timers = new FakeTimers();
        FakeChild.Starter starter = new FakeChild.Starter();
        ArrayDeque<Runnable> jobs = new ArrayDeque<>();
        PhoneParts parts = new PhoneParts(new FakeHome(), new FakeTasks(), new FakeScreen(), new FakeData(),
            new FakeSound(), new FakeApps(), SharedKeyboard.none(), false, Share.none(), fake);
        SessionRegistry registry = new SessionRegistry(timers, starter, parts, new TaskWorkers(jobs::add, jobs::add));
        FakeLink link = new FakeLink();
        Session session = registry.open(Samples.request(Samples.ID), link);
        starter.last().open(57);
        while (!jobs.isEmpty()) jobs.remove().run();

        // Refresh reads current state
        session.controls.refresh();
        while (!jobs.isEmpty()) jobs.remove().run();
        QuickSettingsState first = link.last(QuickSettingsState.class);
        Check.equal(0, first.wifi);
        Check.equal(50, first.brightness);

        // Connection rejects out-of-range value over the wire
        boolean[] aborted = {false};
        ControlConnection connection = new ControlConnection(registry, () -> aborted[0] = true, () -> {});
        java.io.ByteArrayOutputStream wire = new java.io.ByteArrayOutputStream();
        wire.write(Samples.open(Samples.ID).frame());
        wire.write(new GetQuickSettings().frame());
        wire.write(new SetQuickSetting(QuickControl.FLASHLIGHT, 9).frame());
        dev.mirror.link.FrameReader reader = new dev.mirror.link.FrameReader(
            new java.io.ByteArrayInputStream(wire.toByteArray()), dev.mirror.link.LinkMessages.Side.MAC);
        reader.open(dev.mirror.link.LinkMessages.Channel.CONTROL);
        connection.serve(reader);
        byte[] out = connection.queue.take();
        Failure failure = null;
        while (out != null) {
            dev.mirror.link.FrameReader reply = new dev.mirror.link.FrameReader(
                new java.io.ByteArrayInputStream(out), dev.mirror.link.LinkMessages.Side.PHONE);
            reply.open(dev.mirror.link.LinkMessages.Channel.CONTROL);
            dev.mirror.link.LinkMessage message = reply.next();
            if (message instanceof Failure) failure = (Failure) message;
            out = connection.queue.take();
        }
        Check.isTrue(failure != null && failure.code == ErrorCode.MALFORMED_MESSAGE, "expected MALFORMED_MESSAGE failure");
    }

    private static final class FakeControls implements PhoneControls {
        int wifi = OFF;
        int bluetooth = ON;
        int dnd = OFF;
        int flashlight = OFF;
        int brightness = 50;
        int volume = 60;
        final List<String> writes = new ArrayList<>();
        Runnable onWrite = () -> {};

        @Override
        public QuickSettingsState read() {
            return new QuickSettingsState(wifi, bluetooth, dnd, flashlight, brightness, volume);
        }

        @Override
        public void set(QuickControl control, int value) {
            writes.add(control.name() + "=" + value);
            switch (control) {
                case WIFI: wifi = value; break;
                case BLUETOOTH: bluetooth = value; break;
                case DO_NOT_DISTURB: dnd = value; break;
                case FLASHLIGHT: flashlight = value; break;
                case BRIGHTNESS: brightness = value; break;
                case VOLUME: volume = value; break;
            }
            onWrite.run();
        }
    }
}
