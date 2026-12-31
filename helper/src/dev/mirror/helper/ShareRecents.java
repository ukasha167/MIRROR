package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.GetThumbnail;
import dev.mirror.link.LinkMessages.ListRecents;
import dev.mirror.link.LinkMessages.RecentFile;
import dev.mirror.link.LinkMessages.RecentList;
import dev.mirror.link.LinkMessages.TaskOutcome;
import dev.mirror.link.LinkMessages.Thumbnail;
import java.io.IOException;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.function.BiConsumer;

/** Answers the Mac's questions about the phone's newest files. Every call may take a second. */
final class ShareRecents {
    private final SharePhone phone;
    private final Map<UUID, SharePhone.Recent> recents = Share.limited();

    ShareRecents(SharePhone phone) {
        this.phone = phone;
    }

    /** keep gets a way to read each file. */
    LinkMessage[] list(ListRecents message, BiConsumer<SharedFile, SharePhone.Source> keep) {
        RecentList end;
        List<LinkMessage> messages = new ArrayList<>();
        try {
            if (phone == null) throw new UnsupportedOperationException("This phone cannot share.");
            for (SharePhone.Recent recent : phone.recents(message.most)) {
                // The same file keeps its id, so that the Mac keeps its small picture.
                UUID id = UUID.nameUUIDFromBytes(Share.utf8("recent " + recent.path + " " + recent.modifiedMs + " " + recent.size));
                synchronized (this) {
                    recents.put(id, recent);
                }
                keep.accept(new SharedFile(id, recent.path.getFileName().toString(), recent.mime, recent.size), () -> Files.newInputStream(recent.path));
                messages.add(new RecentFile(message.request, id, Share.shorten(recent.path.getFileName().toString()), Share.shorten(recent.mime),
                    recent.size, recent.modifiedMs));
            }
            end = new RecentList(message.request, TaskOutcome.DONE, messages.size(), "");
        } catch (UnsupportedOperationException e) {
            end = new RecentList(message.request, TaskOutcome.NOT_SUPPORTED, 0, ControlConnection.shorten(String.valueOf(e.getMessage())));
        } catch (IOException | RuntimeException e) {
            Trace.log("No recent files", e);
            end = new RecentList(message.request, TaskOutcome.FAILED, 0, ControlConnection.shorten(String.valueOf(e.getMessage())));
        }
        messages.add(end);
        return messages.toArray(new LinkMessage[0]);
    }

    LinkMessage thumbnail(GetThumbnail message) {
        SharePhone.Recent recent;
        synchronized (this) {
            recent = recents.get(message.file);
        }
        byte[] jpeg = new byte[0];
        try {
            if (recent != null && phone != null) jpeg = phone.thumbnail(recent);
        } catch (RuntimeException e) {
            Trace.log("No small picture", e);
        }
        return new Thumbnail(message.request, jpeg);
    }
}
