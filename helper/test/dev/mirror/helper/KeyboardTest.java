package dev.mirror.helper;

import dev.mirror.link.KeyboardChannel;
import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.EditText;
import dev.mirror.link.LinkMessages.Side;
import dev.mirror.link.LinkMessages.TextAction;
import dev.mirror.link.LinkMessages.TextCaret;
import dev.mirror.link.LinkMessages.TextField;
import dev.mirror.link.LinkMessages.TextKind;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;

/** Mirror Keyboard is selected while the Mac is in use, and at no other time. */
public final class KeyboardTest {
    private static final String OWN = "com.example/.Keys";
    private static final TextField FIELD = new TextField(1, TextKind.TEXT, 0, "Hi", 2, 2, false);
    private static final TextCaret CARET = new TextCaret(1, 10, 20, 40);
    private static final EditText EDIT = new EditText(1, TextAction.INSERT, 0, 0, "é", 0);

    private static final class FakeKeyboard implements PhoneKeyboard {
        final List<String> calls = new ArrayList<>();
        final List<LinkMessage> typed = new ArrayList<>();
        String selected = OWN;
        boolean missing;
        Events events;

        @Override public String selected() { return selected; }
        @Override public void enable() { calls.add("enable"); }
        @Override public void disable() { calls.add("disable"); }
        @Override public void select(String id) {
            calls.add("select " + (id.equals(MIRROR) ? "mirror" : id));
            selected = id;
        }
        @Override public Line connect(Events to) {
            if (missing) throw new UnsupportedOperationException("no app");
            calls.add("connect");
            events = to;
            return new Line() {
                @Override public void send(LinkMessage message) { typed.add(message); }
                @Override public void leave() { calls.add("leave"); }
                @Override public void close() { calls.add("close"); }
            };
        }
        String take() {
            String all = String.join(", ", calls);
            calls.clear();
            return all;
        }
    }

    private static final String TAKEN = "connect, enable, select mirror";
    private static final String GIVEN = "select " + OWN + ", close, disable";

    private final FakeTimers timers = new FakeTimers();
    private final FakeKeyboard phone = new FakeKeyboard();
    private final ArrayDeque<Runnable> jobs = new ArrayDeque<>();
    private final SharedKeyboard keyboard = new SharedKeyboard(phone, jobs::add, timers);
    private final FakeSound sound = new FakeSound();
    private final FakeChild.Starter starter = new FakeChild.Starter();
    private final SessionRegistry registry = new SessionRegistry(timers, starter, new PhoneParts(new FakeHome(), new FakeTasks(),
        new FakeScreen(), new FakeData(), sound, new FakeApps(), keyboard, false), new TaskWorkers(jobs::add, jobs::add));
    private final FakeLink link = new FakeLink();
    private final Session session = registry.open(Samples.request(Samples.ID), link);

    private void run() {
        while (!jobs.isEmpty()) jobs.remove().run();
    }

    private KeyboardTest() {
        starter.last().open(57);
        run();
    }

    private void click() {
        byte[] touch = new byte[32];
        touch[0] = 2;
        session.sendToChild(link, touch);
        run();
    }

    private void touchPhone() {
        Runnable touched = sound.touched;
        sound.touched = null;
        touched.run();
        run();
    }

    public static void aSessionTakesTheKeyboardAndGivesItBack() {
        KeyboardTest test = new KeyboardTest();
        Check.equal(TAKEN, test.phone.take());
        test.click();
        Check.equal("", test.phone.take());
        test.session.end(dev.mirror.link.LinkMessages.EndReason.CLOSED_BY_MAC);
        test.run();
        Check.equal(GIVEN, test.phone.take());
    }

    public static void aTouchOnThePhoneGivesItBackAlsoWhenLocked() {
        for (boolean locked : new boolean[] {false, true}) {
            KeyboardTest test = new KeyboardTest();
            test.phone.take();
            test.sound.locked = locked;
            test.phone.events.message(57, FIELD);
            test.touchPhone();
            Check.equal(GIVEN, test.phone.take());
            Check.equal(TextKind.NONE, test.link.last(TextField.class).kind);
            test.click();
            Check.equal(TAKEN, test.phone.take());
        }
    }

    public static void newsGoesToTheSessionOfTheDisplay() {
        KeyboardTest test = new KeyboardTest();
        test.phone.take();
        test.phone.events.message(57, FIELD);
        test.phone.events.message(57, CARET);
        Check.equal(FIELD, test.link.last(TextField.class));
        Check.equal(CARET, test.link.last(TextCaret.class));
        FakeLink next = new FakeLink();
        test.session.resume(next);
        Check.equal(FIELD, next.last(TextField.class));
        Check.equal(CARET, next.last(TextCaret.class));
        test.session.type(test.link, EDIT);
        Check.equal(0, test.phone.typed.size());
        test.session.type(next, EDIT);
        Check.equal(List.of(EDIT), test.phone.typed);
    }

    public static void aTextFieldElsewhereGetsTheUsersKeyboard() {
        KeyboardTest test = new KeyboardTest();
        test.phone.take();
        test.phone.events.message(0, new TextField(2, TextKind.NONE, 0, "", 0, 0, false));
        test.run();
        Check.equal("", test.phone.take());
        test.phone.events.message(0, FIELD);
        test.run();
        Check.equal(GIVEN, test.phone.take());
        Check.equal(null, test.link.last(TextField.class));
    }

    public static void theUsersOwnChoiceStays() {
        KeyboardTest test = new KeyboardTest();
        test.phone.take();
        test.phone.selected = "com.example/.Other";
        test.touchPhone();
        Check.equal("close, disable", test.phone.take());
    }

    /** The helper before this one was killed, so nobody knows the user's own keyboard. */
    public static void anUnknownKeyboardIsLeftToAndroid() {
        KeyboardTest test = new KeyboardTest();
        test.touchPhone();
        test.phone.take();
        test.phone.selected = PhoneKeyboard.MIRROR;
        SharedKeyboard second = new SharedKeyboard(test.phone, Runnable::run, test.timers);
        second.open(60, message -> {});
        second.end(60);
        Check.equal("connect, enable, select mirror, leave, close", test.phone.take());
    }

    public static void aKeyboardThatLeftOrDiedComesBackWithTheNextClick() {
        KeyboardTest test = new KeyboardTest();
        test.phone.take();
        PhoneKeyboard.Events old = test.phone.events;
        old.left();
        test.run();
        Check.equal("close, disable", test.phone.take());
        test.phone.selected = OWN;
        test.click();
        Check.equal(TAKEN, test.phone.take());
        old.died();
        test.run();
        Check.equal("", test.phone.take());
        test.phone.events.died();
        test.run();
        Check.equal("close", test.phone.take());
    }

    public static void aPhoneWithoutItIsAskedOnceInTenSeconds() {
        KeyboardTest test = new KeyboardTest();
        test.touchPhone();
        test.phone.take();
        test.phone.missing = true;
        test.click();
        test.phone.missing = false;
        test.timers.advance(SharedKeyboard.RETRY_MS - 1);
        test.click();
        Check.equal("", test.phone.take());
        test.session.heard(test.link);
        test.timers.advance(1);
        test.click();
        Check.equal(TAKEN, test.phone.take());
    }

    public static void aFrameIsReadBackAndDamageIsRefused() throws Exception {
        Check.equal(EDIT, KeyboardChannel.read(EDIT.frame(), Side.MAC));
        for (byte[] bad : new byte[][] {null, {}, {0}, EDIT.frame()}) {
            try {
                KeyboardChannel.read(bad, Side.PHONE);
            } catch (java.io.IOException e) {
                continue;
            }
            throw new AssertionError("read a bad frame");
        }
    }
}
