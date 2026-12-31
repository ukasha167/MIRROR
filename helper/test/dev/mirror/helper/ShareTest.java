package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.DragState;
import dev.mirror.link.LinkMessages.DragStep;
import dev.mirror.link.LinkMessages.FetchData;
import dev.mirror.link.LinkMessages.FetchEnded;
import dev.mirror.link.LinkMessages.FetchFile;
import dev.mirror.link.LinkMessages.FetchStarted;
import dev.mirror.link.LinkMessages.FileOutcome;
import dev.mirror.link.LinkMessages.FileUnavailable;
import dev.mirror.link.LinkMessages.ListRecents;
import dev.mirror.link.LinkMessages.PhoneClipboard;
import dev.mirror.link.LinkMessages.PhoneDragTaken;
import dev.mirror.link.LinkMessages.PhoneItem;
import dev.mirror.link.LinkMessages.PrepareDrag;
import dev.mirror.link.LinkMessages.RecentFile;
import dev.mirror.link.LinkMessages.RecentList;
import dev.mirror.link.LinkMessages.SetClipboard;
import dev.mirror.link.LinkMessages.ShareFile;
import dev.mirror.link.LinkMessages.ShowDownloads;
import dev.mirror.link.LinkMessages.ShowSaved;
import dev.mirror.link.LinkMessages.WantFile;
import dev.mirror.link.LinkMessages.WatchClipboard;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.function.Consumer;

/** Drags, copies and files between the Mac and apps, with a phone and a Mac in memory. */
public final class ShareTest {
    private static final UUID FILE = new UUID(1, 2);
    private static final UUID OTHER = new UUID(3, 4);

    private static final class FakeShare implements SharePhone {
        final List<String> calls = new ArrayList<>();
        Events events;
        Consumer<Clip> copied;
        List<Recent> recents = List.of();
        boolean fails;

        @Override public void listen(Events to) { events = to; }
        @Override public void openCorner(int display) { calls.add("open " + display); }
        @Override public void closeCorner(int display) { calls.add("close " + display); }
        @Override public void prepareDrag(int display, int drag, List<SharedFile> files) {
            if (fails) throw new IllegalStateException("no corner");
            calls.add("drag " + drag + " on " + display + names(files));
        }
        @Override public void setClipboard(String text, String html, List<SharedFile> files) { calls.add("copy " + text + "|" + html + names(files)); }
        @Override public Runnable watchClipboard(Consumer<Clip> to) {
            copied = to;
            return () -> copied = null;
        }
        @Override public List<Recent> recents(int most) { return recents; }
        @Override public byte[] thumbnail(Recent file) { return new byte[] {7}; }
        @Override public void show(int display, SharedFile file, boolean shares) { calls.add("show " + file.name + " " + shares); }
        @Override public void showDownloads(int display) { calls.add("downloads on " + display); }
        @Override public void showProgress(String title, boolean toPhone, long done, long total) { calls.add(title + " " + done + "/" + total); }

        private static String names(List<SharedFile> files) {
            StringBuilder names = new StringBuilder();
            for (SharedFile file : files) names.append(" ").append(file.name);
            return names.toString();
        }
    }

    private final FakeShare phone = new FakeShare();
    private final Share share = new Share(phone, Paths.get("/download"), Runnable::run, Runnable::run);
    private final FakeLink mac = new FakeLink();

    private void offer(UUID id, String name) {
        Check.equal(null, share.handle(mac, new ShareFile(id, name, "image/png", 3)));
    }

    public static void aDragNamesItsFilesFirst() {
        ShareTest test = new ShareTest();
        test.offer(FILE, "a.png");
        test.offer(OTHER, "b.png");
        Check.equal(null, test.share.handle(test.mac, new PrepareDrag(5, 57, 2)));
        Check.equal(List.of("drag 5 on 57 a.png b.png"), test.phone.calls);
        Check.isTrue(test.share.handle(test.mac, new PrepareDrag(6, 57, 1)) != null, "the files belong to the first drag");
        test.phone.events.dragStep(5, DragStep.READY);
        Check.equal(DragStep.READY, test.mac.last(DragState.class).step);
    }

    public static void aPhoneWithoutACornerFailsTheDrag() {
        ShareTest test = new ShareTest();
        test.phone.fails = true;
        test.offer(FILE, "a.png");
        test.share.handle(test.mac, new PrepareDrag(5, 57, 1));
        Check.equal(DragStep.FAILED, test.mac.last(DragState.class).step);
    }

    public static void badNamesAreRefused() {
        ShareTest test = new ShareTest();
        for (String name : new String[] {"../a", "a/b", "", "."}) {
            Check.isTrue(test.share.handle(test.mac, new ShareFile(FILE, name, "", 3)) != null, "'" + name + "' is refused");
            Check.isTrue(test.share.handle(test.mac, new ShowSaved(57, name, "", false)) != null, "'" + name + "' does not open");
        }
        Check.equal(List.of(), test.phone.calls);
    }

    public static void theDownloadFolderOpensOnTheDisplay() {
        ShareTest test = new ShareTest();
        Check.isTrue(Share.takes(new ShowDownloads(57)), "it is for this class");
        Check.equal(null, test.share.handle(test.mac, new ShowDownloads(57)));
        Check.equal(List.of("downloads on 57"), test.phone.calls);
    }

    public static void anAppThatOpensAFileWaitsForTheMac() throws Exception {
        ShareTest test = new ShareTest();
        Path file = Files.createTempFile("mirror-share", ".png");
        try {
            test.offer(FILE, "a.png");
            test.share.handle(test.mac, new SetClipboard(new byte[0], new byte[0], 1));
            CompletableFuture<Path> app = CompletableFuture.supplyAsync(() -> want(test, FILE));
            while (test.mac.last(WantFile.class) == null) Thread.sleep(5);
            Check.equal(FILE, test.mac.last(WantFile.class).file);
            Check.isTrue(!app.isDone(), "the app waits");
            test.share.arrived(FILE, file);
            Check.equal(file, app.get(5, TimeUnit.SECONDS));
            Check.equal(file, want(test, FILE));
        } finally {
            Files.delete(file);
        }
    }

    public static void aFileThatTheMacDoesNotHaveEndsTheWait() throws Exception {
        ShareTest test = new ShareTest();
        test.offer(FILE, "a.png");
        test.share.handle(test.mac, new SetClipboard(new byte[0], new byte[0], 1));
        CompletableFuture<Path> app = CompletableFuture.supplyAsync(() -> want(test, FILE));
        while (test.mac.last(WantFile.class) == null) Thread.sleep(5);
        test.share.handle(test.mac, new FileUnavailable(FILE));
        Check.equal(null, app.get(5, TimeUnit.SECONDS));
        Check.equal(null, want(test, OTHER));
    }

    private static Path want(ShareTest test, UUID id) {
        try {
            return test.share.want(id);
        } catch (IOException e) {
            return null;
        }
    }

    public static void aCopyOnThePhoneNamesItsFiles() {
        ShareTest test = new ShareTest();
        test.share.handle(test.mac, new WatchClipboard(true));
        SharedFile file = new SharedFile(FILE, "a.png", "image/png", SharedFile.UNKNOWN_SIZE);
        test.phone.copied.accept(new SharePhone.Clip("hé", "", List.of(file), id -> () -> new ByteArrayInputStream(new byte[] {1})));
        Check.equal(-1L, test.mac.last(PhoneItem.class).size);
        PhoneClipboard clip = test.mac.last(PhoneClipboard.class);
        Check.equal(1, clip.files);
        Check.equal("hé", new String(clip.text, java.nio.charset.StandardCharsets.UTF_8));
        int before = test.mac.sent.size();
        test.phone.copied.accept(new SharePhone.Clip("x".repeat(Share.LONGEST_TEXT + 1), "", List.of(), id -> null));
        Check.equal(before, test.mac.sent.size());
        test.share.handle(test.mac, new WatchClipboard(false));
        Check.equal(null, test.phone.copied);
    }

    public static void onlyTheNewestConnectionEndsTheWatch() {
        ShareTest test = new ShareTest();
        test.share.handle(test.mac, new WatchClipboard(true));
        FakeLink next = new FakeLink();
        test.share.handle(next, new WatchClipboard(true));
        test.share.lost(test.mac);
        Check.isTrue(test.phone.copied != null, "the new connection still watches");
        test.share.lost(next);
        Check.equal(null, test.phone.copied);
    }

    public static void theMacFetchesWhatAnAppDropped() throws Exception {
        ShareTest test = new ShareTest();
        byte[] film = TransferTest.data((1 << 20) + 9, 3);
        test.share.handle(test.mac, new WatchClipboard(false));
        test.phone.events.dragTaken(57, "", List.of(new SharedFile(FILE, "f", "", film.length)), id -> () -> new ByteArrayInputStream(film));
        Check.equal(1, test.mac.last(PhoneDragTaken.class).files);

        for (int offset : new int[] {0, 5, 1 << 20, film.length}) {
            List<LinkMessage> sent = new ArrayList<>();
            Check.equal(null, new FileFetch(test.share, MacPage.none(), new FakeTimers(), sent::add, () -> {}).run(new FetchFile(FILE, offset)));
            Check.equal((long) offset, ((FetchStarted) sent.get(0)).offset);
            int at = offset;
            for (LinkMessage part : sent.subList(1, sent.size() - 1)) {
                byte[] data = ((FetchData) part).data;
                Check.equal(Arrays.copyOfRange(film, at, at + data.length), data);
                at += data.length;
            }
            Check.equal(film.length, at);
            FetchEnded end = (FetchEnded) sent.get(sent.size() - 1);
            Check.equal(FileOutcome.DONE, end.outcome);
            Check.equal(TransferTest.hash(film), end.hash);
        }
        List<LinkMessage> sent = new ArrayList<>();
        new FileFetch(test.share, MacPage.none(), new FakeTimers(), sent::add, () -> {}).run(new FetchFile(OTHER, 0));
        Check.equal(FileOutcome.FAILED, ((FetchEnded) sent.get(0)).outcome);
    }

    public static void recentFilesKeepTheirIds() throws Exception {
        String rows = "Row: 0 _size=12, date_modified=1790000000, mime_type=image/jpeg, _data=/storage/emulated/0/DCIM/a, b.jpg\n"
            + "Row: 1 _size=5, date_modified=1780000000, mime_type=text/plain, _data=/storage/emulated/0/Download/.mirror-transfer-1/x\n"
            + "Row: 2 _size=7, date_modified=1770000000, mime_type=video/mp4, _data=/storage/emulated/0/Movies/c.mp4\nRow: 3 _si";
        ShareTest test = new ShareTest();
        test.phone.recents = RecentRows.read(rows, 10);
        Check.equal(2, test.phone.recents.size());
        Check.equal(1, RecentRows.read(rows, 1).size());
        test.share.handle(test.mac, new ListRecents(1, 10));
        RecentFile first = (RecentFile) test.mac.sent.get(0);
        Check.equal("a, b.jpg", first.name);
        Check.equal(1790000000000L, first.modifiedMs);
        Check.equal(2, test.mac.last(RecentList.class).count);
        test.share.handle(test.mac, new ListRecents(2, 10));
        Check.equal(first.file, ((RecentFile) test.mac.sent.get(3)).file);
        Check.isTrue(test.share.files.source(first.file) != null, "the Mac can fetch it");
    }
}
