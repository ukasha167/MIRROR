package dev.mirror.helper;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import android.os.RemoteException;
import dev.mirror.link.ContinuityChannel;
import dev.mirror.link.LinkMessages.CallAction;
import dev.mirror.link.LinkMessages.MediaAction;
import dev.mirror.link.LinkMessages.NotificationKind;
import dev.mirror.link.LinkMessages.NowPlaying;
import dev.mirror.link.LinkMessages.PhoneNotification;

/** Talks to dev.mirror.companion's ContinuityProvider over Binder. See ContinuityChannel. */
final class AndroidContinuity implements ContinuityPhone {
    private interface Write {
        void to(Parcel data);
    }

    private volatile Events events;
    private IBinder app;

    @Override
    public void listen(Events events) {
        this.events = events;
    }

    private synchronized IBinder app() {
        if (app != null && app.isBinderAlive()) return app;
        IBinder found = AppBridge.connect(ContinuityChannel.AUTHORITY, ContinuityChannel.METHOD, ContinuityChannel.BINDER, new Ear());
        try {
            found.linkToDeath(this::appDied, 0);
        } catch (RemoteException e) {
            throw new IllegalStateException("Mirror's app ended while it answered.", e);
        }
        app = found;
        return app;
    }

    /** An update of the app or Android's need for memory ends it. */
    private void appDied() {
        synchronized (this) {
            app = null;
        }
        Events target = events;
        if (target != null) target.appDied();
    }

    private void tell(int code, Write write) {
        Parcel data = Parcel.obtain();
        try {
            data.writeInterfaceToken(ContinuityChannel.INTERFACE);
            write.to(data);
            app().transact(code, data, null, IBinder.FLAG_ONEWAY);
        } catch (RemoteException e) {
            throw new IllegalStateException("Mirror's app does not answer continuity.", e);
        } finally {
            data.recycle();
        }
    }

    @Override
    public void sync() {
        tell(ContinuityChannel.SYNC, data -> {});
    }

    @Override
    public void reply(String key, String text) {
        tell(ContinuityChannel.REPLY, data -> {
            data.writeString(key);
            data.writeString(text);
        });
    }

    @Override
    public void invokeAction(String key, int index) {
        tell(ContinuityChannel.ACTION, data -> {
            data.writeString(key);
            data.writeInt(index);
        });
    }

    @Override
    public void dismiss(String key) {
        tell(ContinuityChannel.DISMISS, data -> data.writeString(key));
    }

    @Override
    public void open(String key, int display) {
        tell(ContinuityChannel.OPEN, data -> {
            data.writeString(key);
            data.writeInt(display);
        });
    }

    @Override
    public void mediaCommand(MediaAction action) {
        tell(ContinuityChannel.MEDIA_COMMAND, data -> data.writeInt(action.value));
    }

    @Override
    public void seekMedia(long positionMs) {
        tell(ContinuityChannel.SEEK, data -> data.writeLong(positionMs));
    }

    @Override
    public void answerCall(String key) {
        tell(ContinuityChannel.ANSWER_CALL, data -> data.writeString(key));
    }

    @Override
    public void hangUp(String key) {
        tell(ContinuityChannel.HANG_UP, data -> data.writeString(key));
    }

    @Override
    public void callCommand(String key, CallAction action) {
        tell(ContinuityChannel.CALL_COMMAND, data -> {
            data.writeString(key);
            data.writeInt(action.value);
        });
    }

    private final class Ear extends Binder {
        @Override
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
            if (code < ContinuityChannel.NOTIFICATION || code > ContinuityChannel.NOW_PLAYING) {
                return super.onTransact(code, data, reply, flags);
            }
            try {
                data.enforceInterface(ContinuityChannel.INTERFACE);
                take(code, data);
            } catch (RuntimeException e) {
                Trace.log("A continuity message from Mirror's app cannot be read", e);
            }
            return true;
        }

        private void take(int code, Parcel data) {
            Events target = events;
            if (target == null) return;
            switch (code) {
                case ContinuityChannel.NOTIFICATION: {
                    String key = nonNull(data.readString());
                    String appName = nonNull(data.readString());
                    String appLabel = nonNull(data.readString());
                    String title = nonNull(data.readString());
                    String text = nonNull(data.readString());
                    long timestampMs = data.readLong();
                    int rawKind = data.readInt();
                    NotificationKind kind = NotificationKind.ALERT;
                    for (NotificationKind each : NotificationKind.values()) {
                        if (each.value == rawKind) kind = each;
                    }
                    boolean clearable = data.readInt() == 1;
                    String replyLabel = nonNull(data.readString());
                    String actions = nonNull(data.readString());
                    String liveStatus = nonNull(data.readString());
                    int progress = Math.max(0, Math.min(255, data.readInt()));
                    long chronometerEndMs = data.readLong();
                    long accentColor = data.readInt() & 0xffffffffL;
                    byte[] icon = data.createByteArray();
                    if (icon == null) icon = new byte[0];
                    boolean redacted = data.readInt() == 1;
                    boolean quiet = data.readInt() == 1;
                    target.notification(new PhoneNotification(key, appName, appLabel, title, text, timestampMs,
                        kind, clearable, replyLabel, actions, liveStatus, progress, chronometerEndMs,
                        accentColor, icon, redacted, quiet));
                    break;
                }
                case ContinuityChannel.REMOVED:
                    target.removed(nonNull(data.readString()));
                    break;
                case ContinuityChannel.NOW_PLAYING: {
                    boolean active = data.readInt() == 1;
                    boolean playing = data.readInt() == 1;
                    String appName = nonNull(data.readString());
                    String appLabel = nonNull(data.readString());
                    String title = nonNull(data.readString());
                    String artist = nonNull(data.readString());
                    String album = nonNull(data.readString());
                    long durationMs = data.readLong();
                    long positionMs = data.readLong();
                    byte[] art = data.createByteArray();
                    if (art == null) art = new byte[0];
                    target.nowPlaying(new NowPlaying(active, playing, appName, appLabel, title, artist, album,
                        durationMs, positionMs, art));
                    break;
                }
                default:
                    break;
            }
        }

        private String nonNull(String value) {
            return value == null ? "" : value;
        }
    }
}
