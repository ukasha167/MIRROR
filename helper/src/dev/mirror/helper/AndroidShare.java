package dev.mirror.helper;

import android.app.ActivityOptions;
import android.app.DownloadManager;
import android.content.ClipData;
import android.content.Intent;
import android.net.Uri;
import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import android.os.ParcelFileDescriptor;
import android.os.RemoteException;
import android.provider.DocumentsContract;
import dev.mirror.link.LinkMessages.DragStep;
import dev.mirror.link.ShareChannel;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Consumer;

/** Drags, files and notices through the Android app. The layouts are in ShareChannel. */
final class AndroidShare implements SharePhone {
    private static final int MOST_FILES = 100;

    private interface Write {
        void to(Parcel data);
    }

    private final AndroidCorner corner;
    private final AndroidClipboard clipboard;
    private final AndroidRecents recents;
    private final AndroidScreen screen;
    private final Map<Integer, Runnable> watches = new ConcurrentHashMap<>();
    private final Executor worker = TaskWorkers.worker("corner");
    private final AtomicBoolean isLooking = new AtomicBoolean();
    private Events events;
    private IBinder app;

    AndroidShare(AndroidTasks tasks, AndroidScreen screen, SystemCommand command) {
        this.screen = screen;
        corner = new AndroidCorner(tasks);
        clipboard = new AndroidClipboard(command);
        recents = new AndroidRecents(command);
    }

    @Override
    public void listen(Events events) {
        this.events = events;
    }

    /** Android ends the app at times. The next call starts it again. */
    private synchronized IBinder app() {
        if (app != null && app.isBinderAlive()) return app;
        app = AppBridge.connect(ShareChannel.AUTHORITY, ShareChannel.METHOD, ShareChannel.BINDER, new Ear());
        return app;
    }

    private void tell(int code, Write write) {
        Parcel data = Parcel.obtain();
        try {
            data.writeInterfaceToken(ShareChannel.INTERFACE);
            write.to(data);
            app().transact(code, data, null, IBinder.FLAG_ONEWAY);
        } catch (RemoteException e) {
            throw new IllegalStateException("Mirror's app does not listen.", e);
        } finally {
            data.recycle();
        }
    }

    @Override
    public void openCorner(int display) {
        // The corner tells the app's side of the news, which needs the way to us.
        app();
        corner.open(display);
        Runnable old = watches.put(display, screen.watch(() -> look(), task -> {}));
        if (old != null) old.run();
        look();
    }

    /** Many changes come together, and one look sees them all. */
    private void look() {
        if (!isLooking.compareAndSet(false, true)) return;
        worker.execute(() -> {
            isLooking.set(false);
            SessionScreen.guarded("The corner is covered", () -> {
                for (int each : watches.keySet()) corner.raise(each);
            });
        });
    }

    @Override
    public void closeCorner(int display) {
        Runnable watch = watches.remove(display);
        if (watch != null) watch.run();
        tell(ShareChannel.CLOSE_CORNER, data -> data.writeInt(display));
    }

    @Override
    public void prepareDrag(int display, int drag, List<SharedFile> files) {
        if (corner.isOpen(display)) corner.raise(display);
        else corner.open(display);
        tell(ShareChannel.PREPARE_DRAG, data -> {
            data.writeInt(display);
            data.writeInt(drag);
            write(data, files);
        });
    }

    @Override
    public void setClipboard(String text, String html, List<SharedFile> files) {
        // Only the app may give others the right to read its files. Text needs no app.
        if (files.isEmpty()) {
            clipboard.set(text, html);
            return;
        }
        tell(ShareChannel.SET_CLIPBOARD, data -> {
            data.writeString(text.isEmpty() ? null : text);
            data.writeString(html.isEmpty() ? null : html);
            write(data, files);
        });
    }

    @Override
    public Runnable watchClipboard(Consumer<Clip> copied) {
        return clipboard.watch(copied);
    }

    @Override
    public List<Recent> recents(int most) throws IOException {
        return recents.list(most);
    }

    @Override
    public byte[] thumbnail(Recent file) {
        return recents.thumbnail(file);
    }

    @Override
    public void show(int display, SharedFile file, boolean shares) {
        // As SharedFile.address in the app.
        Uri address = new Uri.Builder().scheme("content").authority(ShareChannel.AUTHORITY).appendPath(file.id.toString())
            .appendPath(file.name).appendQueryParameter("type", file.mime).appendQueryParameter("size", Long.toString(file.size)).build();
        Intent intent = shares ? new Intent(Intent.ACTION_SEND).setType(file.mime).putExtra(Intent.EXTRA_STREAM, address)
            : new Intent(Intent.ACTION_VIEW).setDataAndType(address, file.mime);
        intent.setClipData(new ClipData(file.name, new String[] {file.mime}, new ClipData.Item(address)));
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        Intent start = shares ? Intent.createChooser(intent, null).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION) : intent;
        corner.start(start.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), ActivityOptions.makeBasic().setLaunchDisplayId(display));
    }

    @Override
    public void showDownloads(int display) {
        ActivityOptions there = ActivityOptions.makeBasic().setLaunchDisplayId(display);
        try {
            corner.start(new Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), there);
        } catch (IllegalStateException e) {
            // No app lists downloads here. Any file manager can show the folder.
            Uri folder = DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", "primary:Download");
            corner.start(new Intent(Intent.ACTION_VIEW).setDataAndType(folder, DocumentsContract.Document.MIME_TYPE_DIR)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), there);
        }
    }

    @Override
    public void showProgress(String title, boolean toPhone, long done, long total) {
        tell(ShareChannel.PROGRESS, data -> {
            data.writeString(title);
            data.writeInt(toPhone ? 1 : 0);
            data.writeLong(done);
            data.writeLong(total);
        });
    }

    static void write(Parcel data, List<SharedFile> files) {
        data.writeInt(files.size());
        for (SharedFile file : files) write(data, file);
    }

    static void write(Parcel data, SharedFile file) {
        data.writeLong(file.id.getMostSignificantBits());
        data.writeLong(file.id.getLeastSignificantBits());
        data.writeString(file.name);
        data.writeString(file.mime);
        data.writeLong(file.size);
    }

    static List<SharedFile> read(Parcel data) {
        int count = data.readInt();
        if (count < 0 || count > MOST_FILES) throw new IllegalArgumentException(count + " files. Expected at most " + MOST_FILES + ".");
        List<SharedFile> files = new ArrayList<>();
        for (int i = 0; i < count; i++) files.add(readOne(data));
        return files;
    }

    static SharedFile readOne(Parcel data) {
        return new SharedFile(new UUID(data.readLong(), data.readLong()), String.valueOf(data.readString()),
            String.valueOf(data.readString()), data.readLong());
    }

    /** Opens a file that an app gave to ours. */
    InputStream open(UUID id) throws IOException {
        Parcel data = Parcel.obtain();
        Parcel reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(ShareChannel.INTERFACE);
            data.writeLong(id.getMostSignificantBits());
            data.writeLong(id.getLeastSignificantBits());
            app().transact(ShareChannel.OPEN_ITEM, data, reply, 0);
            if (reply.readInt() != 1) throw new IOException(String.valueOf(reply.readString()));
            return new ParcelFileDescriptor.AutoCloseInputStream(ParcelFileDescriptor.CREATOR.createFromParcel(reply));
        } catch (RemoteException e) {
            throw new IOException("Mirror's app does not answer.", e);
        } finally {
            data.recycle();
            reply.recycle();
        }
    }

    /** What the app calls. Android gives this object to it alone. */
    private final class Ear extends Binder {
        @Override
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
            if (code < ShareChannel.DRAG_STEP || code > ShareChannel.WANT_FILE) return super.onTransact(code, data, reply, flags);
            try {
                data.enforceInterface(ShareChannel.INTERFACE);
                take(code, data, reply);
            } catch (RuntimeException e) {
                Trace.log("A message of Mirror's app cannot be read", e);
            }
            return true;
        }

        private void take(int code, Parcel data, Parcel reply) {
            switch (code) {
                case ShareChannel.DRAG_STEP: {
                    int drag = data.readInt();
                    int step = data.readInt();
                    for (DragStep each : DragStep.values()) if (each.value == step) events.dragStep(drag, each);
                    break;
                }
                case ShareChannel.PHONE_DRAG:
                    events.phoneDrag(data.readInt(), data.readInt() == 1);
                    break;
                case ShareChannel.DRAG_TAKEN: {
                    int display = data.readInt();
                    String text = data.readString();
                    events.dragTaken(display, text == null ? "" : text, read(data), id -> () -> open(id));
                    break;
                }
                default: {
                    if (reply == null) return;
                    try (ParcelFileDescriptor file = ParcelFileDescriptor.open(
                            events.want(new UUID(data.readLong(), data.readLong())).toFile(), ParcelFileDescriptor.MODE_READ_ONLY)) {
                        reply.writeInt(1);
                        file.writeToParcel(reply, 0);
                    } catch (IOException e) {
                        reply.setDataPosition(0);
                        reply.setDataSize(0);
                        reply.writeInt(0);
                        reply.writeString(e.getMessage());
                    }
                }
            }
        }
    }
}
