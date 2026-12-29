package dev.mirror.helper;

import android.os.Binder;
import android.os.Bundle;
import android.os.IBinder;
import android.os.RemoteException;
import dev.mirror.link.AnnounceChannel;

/** Asks dev.mirror.companion's AnnounceProvider. See AnnounceChannel. */
final class AndroidAnnouncer implements Announcer.App {
    /** The app watches it. It has to live as long as this process. */
    private final IBinder own = new Binder();
    /** Kept, because Android tells about the end of a binder only while somebody holds it. */
    private IBinder app;

    @Override
    public void announce(int port, Runnable died) {
        Bundle values = new Bundle();
        values.putInt(AnnounceChannel.PORT, port);
        app = AppBridge.connect(AnnounceChannel.AUTHORITY, AnnounceChannel.METHOD, AnnounceChannel.BINDER, own, values);
        try {
            app.linkToDeath(died::run, 0);
        } catch (RemoteException e) {
            throw new IllegalStateException("Mirror's app ended while it answered.", e);
        }
    }
}
