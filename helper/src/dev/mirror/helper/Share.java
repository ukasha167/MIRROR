package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.DragState;
import dev.mirror.link.LinkMessages.DragStep;
import dev.mirror.link.LinkMessages.FileUnavailable;
import dev.mirror.link.LinkMessages.GetThumbnail;
import dev.mirror.link.LinkMessages.ListRecents;
import dev.mirror.link.LinkMessages.PhoneClipboard;
import dev.mirror.link.LinkMessages.PhoneDrag;
import dev.mirror.link.LinkMessages.PhoneDragTaken;
import dev.mirror.link.LinkMessages.PhoneItem;
import dev.mirror.link.LinkMessages.PrepareDrag;
import dev.mirror.link.LinkMessages.SetClipboard;
import dev.mirror.link.LinkMessages.ShareFile;
import dev.mirror.link.LinkMessages.ShowProgress;
import dev.mirror.link.LinkMessages.ShowDownloads;
import dev.mirror.link.LinkMessages.ShowSaved;
import dev.mirror.link.LinkMessages.WantFile;
import dev.mirror.link.LinkMessages.WatchClipboard;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.Executor;
import java.util.function.Function;

/**
 * What the Mac and the phone's apps give each other without a window: drags, the clipboard and recent files.
 *
 * It answers the control connection that spoke last about these things. A file is offered by name first. The Mac
 * sends one when WantFile asks for it, and an app that opens it waits so long. Files of the phone get an id, with
 * which the Mac fetches them on the files channel.
 */
final class Share implements SharePhone.Events {
    /** A large film over a slow network. The app shows its own progress meanwhile. */
    static final long WAIT_MS = 600_000;
    static final int MOST_FILES = 100;
    /** A ControlConnection may queue 4 MiB. */
    static final int LONGEST_TEXT = 400_000;
    private static final int MOST_KEPT = 1_000;

    /** One file of the Mac. */
    private static final class Offer {
        final SharedFile file;
        boolean isAsked;
        boolean isGone;
        Path path;

        Offer(SharedFile file) {
            this.file = file;
        }
    }

    private final SharePhone phone;
    private final Path download;
    private final Executor worker;
    private final Executor pictures;
    private final Map<UUID, Offer> offers = limited();
    private final Map<UUID, SharePhone.Source> sources = limited();
    private final ShareRecents recents;
    /** What ShareFile named since the last message that uses it. */
    private final List<SharedFile> named = new ArrayList<>();
    private volatile ControlLink mac;
    private Runnable unwatch;

    /** phone is null where there is no such thing, as in most tests. */
    Share(SharePhone phone, Path download, Executor worker, Executor pictures) {
        this.phone = phone;
        this.download = download;
        this.worker = worker;
        this.pictures = pictures;
        recents = new ShareRecents(phone);
        if (phone != null) phone.listen(this);
    }

    static Share none() {
        return new Share(null, null, Runnable::run, Runnable::run);
    }

    static <Value> Map<UUID, Value> limited() {
        return new LinkedHashMap<UUID, Value>() {
            private static final long serialVersionUID = 1;

            @Override
            protected boolean removeEldestEntry(Map.Entry<UUID, Value> eldest) {
                return size() > MOST_KEPT;
            }
        };
    }

    static boolean takes(LinkMessage message) {
        switch (message.type()) {
            case SHARE_FILE: case PREPARE_DRAG: case FILE_UNAVAILABLE: case LIST_RECENTS: case GET_THUMBNAIL:
            case WATCH_CLIPBOARD: case SET_CLIPBOARD: case SHOW_PROGRESS: case SHOW_SAVED: case SHOW_DOWNLOADS: return true;
            default: return false;
        }
    }

    // Displays

    void displayOpened(int display) {
        run("No corner for drags", () -> phone.openCorner(display));
    }

    void displayEnded(int display) {
        run("The corner stays", () -> phone.closeCorner(display));
    }

    // The Mac

    /** Null, or what the Mac did wrong. */
    String handle(ControlLink link, LinkMessage message) {
        mac = link;
        switch (message.type()) {
            case SHARE_FILE: return name((ShareFile) message);
            case PREPARE_DRAG: {
                PrepareDrag drag = (PrepareDrag) message;
                List<SharedFile> files = take(drag.files);
                if (files == null) return "PREPARE_DRAG names " + drag.files + " files. Fewer came before it.";
                run("No drag", () -> {
                    try {
                        need().prepareDrag((int) drag.display, (int) drag.drag, files);
                    } catch (RuntimeException e) {
                        dragStep((int) drag.drag, DragStep.FAILED);
                        throw e;
                    }
                });
                return null;
            }
            case SET_CLIPBOARD: {
                SetClipboard clip = (SetClipboard) message;
                List<SharedFile> files = take(clip.files);
                if (files == null) return "SET_CLIPBOARD names " + clip.files + " files. Fewer came before it.";
                run("The clipboard stays", () -> need().setClipboard(text(clip.text), text(clip.html), files));
                return null;
            }
            case SHOW_SAVED: return show((ShowSaved) message);
            case SHOW_DOWNLOADS: run("The folder does not open", () -> need().showDownloads((int) ((ShowDownloads) message).display)); return null;
            case FILE_UNAVAILABLE: refuse(((FileUnavailable) message).file); return null;
            case WATCH_CLIPBOARD: watch(((WatchClipboard) message).on); return null;
            case LIST_RECENTS: pictures.execute(() -> tell(recents.list((ListRecents) message, this::keep))); return null;
            case GET_THUMBNAIL: pictures.execute(() -> tell(recents.thumbnail((GetThumbnail) message))); return null;
            default: {
                ShowProgress step = (ShowProgress) message;
                run("No progress notice", () -> need().showProgress(step.title, step.toPhone, step.done, step.total));
                return null;
            }
        }
    }

    /** The connection closed. Apps that wait for a file go on waiting: the Mac may come back. */
    void lost(ControlLink link) {
        if (mac != link) return;
        mac = null;
        watch(false);
    }

    private synchronized String name(ShareFile message) {
        if (named.size() >= MOST_FILES) return "More than " + MOST_FILES + " files are named.";
        String mistake = notAName(message.name);
        if (mistake != null) return mistake;
        named.add(new SharedFile(message.file, message.name, message.mime, message.size));
        return null;
    }

    private static String notAName(String name) {
        try {
            return TransferPath.split(name).length == 1 ? null : "A path arrived. Expected one name.";
        } catch (TransferPath.BadNameException e) {
            return e.getMessage();
        }
    }

    private synchronized List<SharedFile> take(int count) {
        if (count > named.size()) return null;
        List<SharedFile> files = new ArrayList<>(named.subList(named.size() - count, named.size()));
        named.clear();
        // A second offer of the same file is a new one: it may have changed.
        for (SharedFile file : files) offers.put(file.id, new Offer(file));
        return files;
    }

    /** The file came from the Mac a moment ago. An app reads it through ours, as after a drop. */
    private String show(ShowSaved message) {
        String mistake = notAName(message.name);
        if (mistake != null) return mistake;
        run("Nothing opens", () -> {
            Path path = download.resolve(message.name);
            SharedFile file = new SharedFile(UUID.randomUUID(), message.name, message.mime, path.toFile().length());
            Offer offer = new Offer(file);
            offer.path = path;
            synchronized (this) {
                offers.put(file.id, offer);
            }
            need().show((int) message.display, file, message.share);
        });
        return null;
    }

    private static String text(byte[] utf8) { return new String(utf8, StandardCharsets.UTF_8); }

    private synchronized void refuse(UUID id) {
        Offer offer = offers.get(id);
        if (offer != null) offer.isGone = true;
        notifyAll();
    }

    /** The files channel has put this file in place. */
    synchronized void arrived(UUID id, Path path) {
        Offer offer = offers.get(id);
        if (offer != null) offer.path = path;
        notifyAll();
    }

    // Files of the Mac

    @Override
    public Path want(UUID id) throws IOException {
        Offer offer;
        synchronized (this) {
            offer = offers.get(id);
            if (offer == null) throw new IOException("The Mac does not offer this file any more.");
            if (offer.path != null && Files.exists(offer.path)) return offer.path;
            offer.path = null;
        }
        long end = System.nanoTime() / 1_000_000 + WAIT_MS;
        ControlLink asked = null;
        synchronized (this) {
            while (offer.path == null) {
                if (offer.isGone) throw new IOException("The Mac cannot send this file.");
                long left = end - System.nanoTime() / 1_000_000;
                if (left <= 0) throw new IOException("The Mac did not send this file.");
                ControlLink now = mac;
                // One question for all that wait, and again after a new connection.
                if (now != null && now != asked) {
                    asked = now;
                    now.send(new WantFile(id));
                }
                try {
                    wait(Math.min(left, 1_000));
                } catch (InterruptedException e) {
                    throw new IOException("The helper stops.");
                }
            }
            return offer.path;
        }
    }

    // Files of the phone

    /** Null for an id that nobody knows. */
    synchronized SharePhone.Source source(UUID id) {
        return sources.get(id);
    }

    private synchronized void keep(UUID id, SharePhone.Source source) {
        sources.put(id, source);
    }

    @Override
    public void dragStep(int drag, DragStep step) {
        tell(new DragState(drag, step));
    }

    @Override
    public void phoneDrag(int display, boolean active) {
        tell(new PhoneDrag(display, active));
    }

    @Override
    public void dragTaken(int display, String text, List<SharedFile> files, Function<UUID, SharePhone.Source> open) {
        List<LinkMessage> messages = items(files, open);
        messages.add(new PhoneDragTaken(display, messages.size(), utf8(text)));
        tell(messages.toArray(new LinkMessage[0]));
    }

    private synchronized List<LinkMessage> items(List<SharedFile> files, Function<UUID, SharePhone.Source> open) {
        List<LinkMessage> messages = new ArrayList<>();
        for (SharedFile file : files.subList(0, Math.min(files.size(), MOST_FILES))) {
            sources.put(file.id, open.apply(file.id));
            messages.add(new PhoneItem(file.id, shorten(file.name), shorten(file.mime), file.size));
        }
        return messages;
    }

    private void watch(boolean on) {
        run("No clipboard", () -> {
            if (unwatch != null) unwatch.run();
            unwatch = on ? need().watchClipboard(this::copied) : null;
        });
    }

    private void copied(SharePhone.Clip clip) {
        byte[] text = utf8(clip.text);
        byte[] html = utf8(clip.html);
        if (text.length == 0 && html.length == 0 && clip.files.isEmpty()) return;
        List<LinkMessage> messages = items(clip.files, clip.sources);
        messages.add(new PhoneClipboard(text, html, messages.size()));
        tell(messages.toArray(new LinkMessage[0]));
    }

    /** Half a text is worse than none. */
    static byte[] utf8(String text) {
        byte[] bytes = text.getBytes(StandardCharsets.UTF_8);
        return bytes.length > LONGEST_TEXT ? new byte[0] : bytes;
    }

    static String shorten(String text) { return text.length() <= 255 ? text : text.substring(0, 255); }

    // Common

    private SharePhone need() {
        if (phone == null) throw new UnsupportedOperationException("This phone cannot share.");
        return phone;
    }

    /** Messages that belong together come together. */
    private void tell(LinkMessage... messages) {
        ControlLink link = mac;
        if (link == null) return;
        synchronized (link) {
            for (LinkMessage message : messages) link.send(message);
        }
    }

    private void run(String problem, SessionScreen.Work work) {
        if (phone != null) worker.execute(() -> SessionScreen.guarded(problem, work));
    }
}
