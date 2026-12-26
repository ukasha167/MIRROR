package dev.mirror.helper;

import android.content.AttributionSource;
import android.os.Binder;
import android.os.Bundle;
import android.os.IBinder;
import android.os.Parcel;
import android.os.RemoteException;
import dev.mirror.link.KeyboardChannel;
import dev.mirror.link.LinkException;
import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.Side;
import java.io.IOException;

/** Selects the keyboard with Android's own command, and reaches Mirror Keyboard through the app's provider. */
final class AndroidKeyboard implements PhoneKeyboard {
    private static final int OWNER = 0;
    private static final String SHELL = "com.android.shell";

    private final SystemCommand command;

    AndroidKeyboard(SystemCommand command) {
        this.command = command;
    }

    @Override
    public String selected() {
        String id = run("/system/bin/cmd", "settings", "get", "secure", "default_input_method").trim();
        return id.equals("null") ? "" : id;
    }

    @Override
    public void enable() {
        change("enable", MIRROR);
    }

    @Override
    public void disable() {
        change("disable", MIRROR);
    }

    @Override
    public void select(String id) {
        change("set", id);
    }

    /** Android prints "Input method X selected for user #0", or that the id is unknown. */
    private void change(String verb, String id) {
        String answer = run("/system/bin/cmd", "input_method", "ime", verb, id).trim();
        String small = answer.toLowerCase(java.util.Locale.ROOT);
        if (small.contains("unknown") || small.contains("error") || small.contains("exception") || small.contains("cannot")) {
            throw new IllegalStateException("Android did not " + verb + " a keyboard: " + answer);
        }
    }

    private String run(String... words) {
        try {
            return command.run(words);
        } catch (IOException e) {
            throw new IllegalStateException(words[1] + " did not run: " + e.getMessage(), e);
        }
    }

    @Override
    public Line connect(Events events) {
        Object manager = AndroidService.find("activity", "android.app.IActivityManager");
        IBinder token = new Binder();
        Object holder = Hidden.call(manager, "getContentProviderExternal",
            new Class<?>[] {String.class, int.class, IBinder.class, String.class}, KeyboardChannel.AUTHORITY, OWNER, token, null);
        if (holder == null) throw new UnsupportedOperationException("The phone has no Mirror Keyboard.");
        try {
            Bundle ours = new Bundle();
            ours.putBinder(KeyboardChannel.BINDER, new Ear(events));
            AttributionSource shell = new AttributionSource.Builder(android.os.Process.myUid()).setPackageName(SHELL).build();
            Bundle theirs = (Bundle) Hidden.call(Hidden.field(holder, "provider"), "call",
                new Class<?>[] {AttributionSource.class, String.class, String.class, String.class, Bundle.class},
                shell, KeyboardChannel.AUTHORITY, KeyboardChannel.METHOD, null, ours);
            IBinder keyboard = theirs == null ? null : theirs.getBinder(KeyboardChannel.BINDER);
            if (keyboard == null) throw new UnsupportedOperationException("Mirror's app gave no keyboard.");
            return new BinderLine(keyboard, events);
        } finally {
            Hidden.call(manager, "removeContentProviderExternal", new Class<?>[] {String.class, IBinder.class},
                KeyboardChannel.AUTHORITY, token);
        }
    }

    private static final class BinderLine implements Line {
        private final IBinder keyboard;
        private final IBinder.DeathRecipient death;

        BinderLine(IBinder keyboard, Events events) {
            this.keyboard = keyboard;
            death = events::died;
            try {
                keyboard.linkToDeath(death, 0);
            } catch (RemoteException e) {
                throw new IllegalStateException("Mirror's app ended.", e);
            }
        }

        @Override
        public void send(LinkMessage message) {
            try {
                byte[] frame = message.frame();
                tell(KeyboardChannel.MESSAGE, frame);
            } catch (LinkException e) {
                Trace.log("A text cannot go to the keyboard", e);
            }
        }

        @Override
        public void leave() {
            tell(KeyboardChannel.LEAVE, null);
        }

        @Override
        public void close() {
            try {
                keyboard.unlinkToDeath(death, 0);
            } catch (java.util.NoSuchElementException e) {
                // It died before.
            }
        }

        private void tell(int code, byte[] frame) {
            Parcel data = Parcel.obtain();
            try {
                data.writeInterfaceToken(KeyboardChannel.INTERFACE);
                if (frame != null) data.writeByteArray(frame);
                keyboard.transact(code, data, null, IBinder.FLAG_ONEWAY);
            } catch (RemoteException e) {
                // died() follows.
                Trace.log("Mirror Keyboard does not listen", e);
            } finally {
                data.recycle();
            }
        }
    }

    /** What Mirror Keyboard calls. */
    private static final class Ear extends Binder {
        private final Events events;

        Ear(Events events) {
            this.events = events;
        }

        @Override
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
            if (code != KeyboardChannel.MESSAGE && code != KeyboardChannel.LEFT) return super.onTransact(code, data, reply, flags);
            try {
                data.enforceInterface(KeyboardChannel.INTERFACE);
                if (code == KeyboardChannel.LEFT) {
                    events.left();
                    return true;
                }
                int displayId = data.readInt();
                events.message(displayId, KeyboardChannel.read(data.createByteArray(), Side.PHONE));
            } catch (IOException | RuntimeException e) {
                Trace.log("A message of Mirror Keyboard cannot be read", e);
            }
            return true;
        }
    }
}
