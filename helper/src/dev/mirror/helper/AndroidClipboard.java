package dev.mirror.helper;

import android.content.ClipData;
import android.content.ClipDescription;
import android.net.Uri;
import dev.mirror.link.ShareChannel;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.PushbackInputStream;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.Executor;
import java.util.function.Consumer;

/** Android's clipboard, which the shell user may read and write in the background. */
final class AndroidClipboard {
    private static final String TYPE = "android.content.IClipboard";
    private static final String LISTENER = "android.content.IOnPrimaryClipChangedListener";
    private static final String SHELL = "com.android.shell";
    /** ClipDescription.EXTRA_IS_SENSITIVE, which Android 13 made public. */
    private static final String SENSITIVE = "android.content.extra.IS_SENSITIVE";

    private final SystemCommand command;
    private final Executor worker = TaskWorkers.worker("clipboard");

    AndroidClipboard(SystemCommand command) {
        this.command = command;
    }

    void set(String text, String html) {
        call("setPrimaryClip", html.isEmpty() ? ClipData.newPlainText(ShareChannel.LABEL, text)
            : ClipData.newHtmlText(ShareChannel.LABEL, text, html));
    }

    Runnable watch(Consumer<SharePhone.Clip> copied) {
        Object listener = AndroidEvents.listener(LISTENER, () -> worker.execute(() -> SessionScreen.guarded("A copy stays on the phone", () -> {
            SharePhone.Clip clip = read();
            if (clip != null) copied.accept(clip);
        })));
        call("addPrimaryClipChangedListener", listener);
        return () -> call("removePrimaryClipChangedListener", listener);
    }

    /** Null for what the Mac sent, for a secret and for nothing. */
    private SharePhone.Clip read() {
        ClipData data = (ClipData) call("getPrimaryClip", null);
        if (data == null || data.getItemCount() == 0) return null;
        ClipDescription about = data.getDescription();
        if (ShareChannel.LABEL.contentEquals(about.getLabel() == null ? "" : about.getLabel())) return null;
        if (about.getExtras() != null && about.getExtras().getBoolean(SENSITIVE)) return null;
        StringBuilder text = new StringBuilder();
        String html = "";
        List<SharedFile> files = new ArrayList<>();
        Map<UUID, SharePhone.Source> sources = new HashMap<>();
        for (int i = 0; i < data.getItemCount(); i++) {
            ClipData.Item item = data.getItemAt(i);
            if (item.getText() != null) text.append(text.length() > 0 ? "\n" : "").append(item.getText());
            if (item.getHtmlText() != null) html = item.getHtmlText();
            Uri uri = item.getUri();
            if (uri == null) continue;
            if (!"content".equals(uri.getScheme())) {
                if (item.getText() == null) text.append(text.length() > 0 ? "\n" : "").append(uri);
                continue;
            }
            String address = uri.toString();
            String mime = about.getMimeTypeCount() > 0 ? about.getMimeType(Math.min(i, about.getMimeTypeCount() - 1)) : "";
            SharedFile file = describe(address, mime);
            files.add(file);
            // Reading the clip gave the shell user the right to read the address.
            sources.put(file.id, () -> open(address));
        }
        return new SharePhone.Clip(text.toString(), html, files, sources::get);
    }

    /** The command tells a failure on its error output only, and prints nothing. */
    private static InputStream open(String address) throws IOException {
        PushbackInputStream content = new PushbackInputStream(new ProcessBuilder("/system/bin/content", "read", "--uri", address)
            .redirectError(new File("/dev/null")).start().getInputStream());
        int first = content.read();
        if (first < 0) throw new IOException("The app does not give this file any more.");
        content.unread(first);
        return content;
    }

    private SharedFile describe(String address, String mime) {
        String name = "";
        long size = SharedFile.UNKNOWN_SIZE;
        try {
            // "Row: 0 _size=12, _display_name=a.jpg". A name may hold anything, so it comes last.
            String row = command.run("/system/bin/content", "query", "--uri", address, "--projection", "_size:_display_name").trim();
            int at = row.indexOf("_display_name=");
            if (at >= 0) name = row.substring(at + "_display_name=".length()).split("\n")[0];
            int from = row.indexOf("_size=");
            if (from >= 0 && from < at) size = Long.parseLong(row.substring(from + "_size=".length(), row.indexOf(',', from)));
        } catch (IOException | RuntimeException e) {
            Trace.log("A copied file has no name", e);
        }
        return new SharedFile(UUID.randomUUID(), name.equals("NULL") ? "" : name, mime, size);
    }

    /**
     * The parameters differ between Android versions: a clip or a listener, the calling package, a tag that may be
     * null, the user and the device, both 0.
     */
    private static Object call(String method, Object first) {
        Object service = AndroidService.find("clipboard", TYPE);
        for (java.lang.reflect.Method each : Hidden.type(TYPE).getMethods()) {
            if (!each.getName().equals(method)) continue;
            Class<?>[] types = each.getParameterTypes();
            Object[] values = new Object[types.length];
            boolean hasPackage = false;
            for (int i = 0; i < types.length; i++) {
                if (types[i] == int.class) values[i] = 0;
                else if (types[i] == boolean.class) values[i] = false;
                else if (types[i] != String.class) values[i] = first;
                else if (!hasPackage) {
                    values[i] = SHELL;
                    hasPackage = true;
                }
            }
            return Hidden.call(service, method, types, values);
        }
        throw new UnsupportedOperationException("This phone has no " + method + ".");
    }
}
