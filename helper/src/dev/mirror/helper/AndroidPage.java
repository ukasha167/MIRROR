package dev.mirror.helper;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import android.os.RemoteException;
import dev.mirror.link.MacChannel;

/** The Android app's screens about the Mac. The layouts are in MacChannel. */
final class AndroidPage implements MacPage.App {
    private interface Write {
        void to(Parcel data);
    }

    private final AndroidShare apps;
    private MacPage.Events events;
    private IBinder app;

    AndroidPage(AndroidShare apps) {
        this.apps = apps;
    }

    @Override
    public void listen(MacPage.Events events) {
        this.events = events;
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
        IBinder found = AppBridge.connect(MacChannel.AUTHORITY, MacChannel.METHOD, MacChannel.BINDER, new Ear());
        try {
            found.linkToDeath(events::appDied, 0);
        } catch (RemoteException e) {
            throw new IllegalStateException("Mirror's app ended while it answered.", e);
        }
        app = found;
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
