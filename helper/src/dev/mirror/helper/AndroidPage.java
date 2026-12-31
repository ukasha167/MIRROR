package dev.mirror.helper;

import android.net.Uri;
import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import android.os.RemoteException;
import dev.mirror.link.MacChannel;

/** The Android app's screens about the Mac. The layouts are in MacChannel. */
final class AndroidPage implements MacPage.App {
    private static final String OBSERVER = "android.database.IContentObserver";

    private interface Write {
        void to(Parcel data);
    }

    private final AndroidShare apps;
    private MacPage.Events events;
    private IBinder app;

    AndroidPage(AndroidShare apps) {
        this.apps = apps;
    }

    /** An app that Android ended asks for the helper through LOOK_ADDRESS. */
    @Override
    public void listen(MacPage.Events events) {
        this.events = events;
        Object service = AndroidService.find("content", "android.content.IContentService");
        Object observer = AndroidEvents.listener(OBSERVER, events::look);
        Uri address = Uri.parse(MacChannel.LOOK_ADDRESS);
        for (java.lang.reflect.Method each : Hidden.type("android.content.IContentService").getMethods()) {
            if (!each.getName().equals("registerContentObserver")) continue;
            // The address, whether what lies below counts, the observer, the user, and the SDK that we were made for.
            Class<?>[] types = each.getParameterTypes();
            Object[] values = new Object[types.length];
            boolean hasUser = false;
            for (int i = 0; i < types.length; i++) {
                if (types[i] == Uri.class) values[i] = address;
                else if (types[i] == boolean.class) values[i] = false;
                else if (types[i] == int.class) {
                    values[i] = hasUser ? android.os.Build.VERSION.SDK_INT : 0;
                    hasUser = true;
                } else values[i] = observer;
            }
            Hidden.call(service, "registerContentObserver", types, values);
            return;
        }
        throw new UnsupportedOperationException("This phone has no registerContentObserver.");
    }

    @Override
    public void state(String name, int reach, int sessions) {
        tell(MacChannel.STATE, data -> {
            data.writeString(name);
            data.writeInt(reach);
            data.writeInt(sessions);
        });
    }

    @Override
    public void moved(SharedFile file, boolean toPhone, boolean inDownload) {
        tell(MacChannel.MOVED, data -> {
            AndroidShare.write(data, file);
            data.writeInt(toPhone ? 1 : 0);
            data.writeInt(inDownload ? 1 : 0);
        });
    }

    private synchronized IBinder app() {
        if (app != null && app.isBinderAlive()) return app;
        app = AppBridge.connect(MacChannel.AUTHORITY, MacChannel.METHOD, MacChannel.BINDER, new Ear());
        return app;
    }

    private void tell(int code, Write write) {
        Parcel data = Parcel.obtain();
        try {
            data.writeInterfaceToken(MacChannel.INTERFACE);
            write.to(data);
            app().transact(code, data, null, IBinder.FLAG_ONEWAY);
        } catch (RemoteException e) {
            throw new IllegalStateException("Mirror's app does not listen.", e);
        } finally {
            data.recycle();
        }
    }

    /** What the app calls. Android gives this object to it alone. */
    private final class Ear extends Binder {
        @Override
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
            if (code < MacChannel.LOOK || code > MacChannel.FORGET) return super.onTransact(code, data, reply, flags);
            boolean isTaken = false;
            try {
                data.enforceInterface(MacChannel.INTERFACE);
                isTaken = take(code, data);
            } catch (RuntimeException e) {
                Trace.log("A message of Mirror's app cannot be read", e);
            }
            if (reply != null) reply.writeInt(isTaken ? 1 : 0);
            return true;
        }

        private boolean take(int code, Parcel data) {
            switch (code) {
                case MacChannel.LOOK: events.look(); return true;
                case MacChannel.GIVE: {
                    String text = data.readString();
                    return events.give(text == null ? "" : text, AndroidShare.read(data), id -> () -> apps.open(id));
                }
                case MacChannel.GIVE_AGAIN: {
                    SharedFile file = AndroidShare.readOne(data);
                    return events.giveAgain(file, data.readInt() == 1);
                }
                case MacChannel.DISCONNECT: events.disconnect(); return true;
                default: events.forget(); return true;
            }
        }
    }
}
