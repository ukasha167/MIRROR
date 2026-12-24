package dev.mirror.helper;

import android.graphics.Bitmap;
import android.hardware.HardwareBuffer;
import java.io.ByteArrayOutputStream;

/** Reads android.window.TaskSnapshot, a picture that Android made of a task. Nothing goes to a file. */
final class TaskSnapshotPicture {
    private TaskSnapshotPicture() {}

    /** False for the empty stand-in that Android makes of an app that blocks screenshots. */
    static boolean isReal(Object snapshot) {
        return (boolean) Hidden.call(snapshot, "isRealSnapshot");
    }

    /** Null when no JPEG of it is small enough. */
    static SmallPicture read(Object snapshot) {
        Bitmap hardware = (Bitmap) Hidden.call(snapshot, "wrapToBitmap");
        if (hardware == null) return null;
        Bitmap full = null;
        try {
            // Memory of the graphics chip can neither be scaled nor compressed.
            full = hardware.copy(Bitmap.Config.ARGB_8888, false);
            if (full == null) return null;
            Bitmap source = full;
            return SmallPicture.of(source.getWidth(), source.getHeight(), (width, height, quality) -> jpeg(source, width, height, quality));
        } finally {
            hardware.recycle();
            if (full != null) full.recycle();
        }
    }

    private static byte[] jpeg(Bitmap source, int width, int height, int quality) {
        Bitmap scaled = Bitmap.createScaledBitmap(source, width, height, true);
        try {
            ByteArrayOutputStream out = new ByteArrayOutputStream(SmallPicture.LARGEST_BYTES);
            scaled.compress(Bitmap.CompressFormat.JPEG, quality, out);
            return out.toByteArray();
        } finally {
            // The same size gives the source itself.
            if (scaled != source) scaled.recycle();
        }
    }

    /** Frees the graphics memory now. The garbage collector does not see how large it is. */
    static void close(Object snapshot) {
        HardwareBuffer buffer = (HardwareBuffer) Hidden.call(snapshot, "getHardwareBuffer");
        if (buffer != null && !buffer.isClosed()) buffer.close();
    }
}
