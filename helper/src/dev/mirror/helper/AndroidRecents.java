package dev.mirror.helper;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Matrix;
import android.media.ExifInterface;
import android.media.MediaDataSource;
import android.media.MediaMetadataRetriever;
import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.RandomAccessFile;
import java.util.List;

/** The newest files of the user, from Android's media store. */
final class AndroidRecents {
    private static final String STORAGE = "/storage/emulated/0/";
    private static final String WHERE = "mime_type IS NOT NULL AND _size>0 AND (_data LIKE '" + STORAGE + "DCIM/%' OR _data LIKE '"
        + STORAGE + "Pictures/%' OR _data LIKE '" + STORAGE + "Movies/%' OR _data LIKE '" + STORAGE + "Download/%')";
    private static final long LIMIT_MS = 5_000;
    private static final int SIDE = 240;
    private static final int QUALITY = 80;

    private final SystemCommand command;

    AndroidRecents(SystemCommand command) {
        this.command = command;
    }

    List<SharePhone.Recent> list(int most) throws IOException {
        String rows = command.run(LIMIT_MS, "/system/bin/content", "query", "--uri", "content://media/external/file?limit=" + most,
            "--projection", "_size:date_modified:mime_type:_data", "--where", WHERE, "--sort", "date_modified DESC");
        return RecentRows.read(rows, most);
    }

    byte[] thumbnail(SharePhone.Recent file) {
        File path = file.path.toFile();
        try {
            Bitmap picture = file.mime.startsWith("image/") ? image(path)
                : file.mime.startsWith("video/") ? video(path) : null;
            if (picture == null) return new byte[0];
            ByteArrayOutputStream jpeg = new ByteArrayOutputStream();
            picture.compress(Bitmap.CompressFormat.JPEG, QUALITY, jpeg);
            return jpeg.toByteArray();
        } catch (IOException e) {
            Trace.log("No small picture", e);
            return new byte[0];
        }
    }

    /**
     * Upright. Android's ThumbnailUtils needs an app's context, and so do its readers when they get a path. The shell
     * user has none, so they get only the bytes.
     */
    private static Bitmap image(File path) throws IOException {
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inJustDecodeBounds = true;
        BitmapFactory.decodeFile(path.getPath(), options);
        int shorter = Math.min(options.outWidth, options.outHeight);
        if (shorter <= 0) return null;
        options.inJustDecodeBounds = false;
        options.inSampleSize = Math.max(1, shorter / SIDE);
        Bitmap small = BitmapFactory.decodeFile(path.getPath(), options);
        if (small == null) return null;
        // A long strip would still be large.
        float scale = Math.min(1, 2f * SIDE / Math.max(small.getWidth(), small.getHeight()));
        Matrix change = new Matrix();
        change.postScale(scale, scale);
        change.postRotate(turn(path));
        return Bitmap.createBitmap(small, 0, 0, small.getWidth(), small.getHeight(), change, true);
    }

    private static int turn(File path) {
        try (InputStream file = new BufferedInputStream(new FileInputStream(path))) {
            switch (new ExifInterface(file).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                case ExifInterface.ORIENTATION_ROTATE_90: return 90;
                case ExifInterface.ORIENTATION_ROTATE_180: return 180;
                case ExifInterface.ORIENTATION_ROTATE_270: return 270;
                default: return 0;
            }
        } catch (IOException e) {
            return 0;
        }
    }

    private static Bitmap video(File path) throws IOException {
        try (FileSource file = new FileSource(path); MediaMetadataRetriever film = new MediaMetadataRetriever()) {
            film.setDataSource(file);
            // The size is the largest one, and the picture keeps its shape.
            return film.getScaledFrameAtTime(-1, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 2 * SIDE, 2 * SIDE);
        } catch (RuntimeException e) {
            throw new IOException(e);
        }
    }

    private static final class FileSource extends MediaDataSource {
        private final RandomAccessFile file;

        FileSource(File path) throws IOException {
            file = new RandomAccessFile(path, "r");
        }

        @Override
        public int readAt(long position, byte[] buffer, int offset, int size) throws IOException {
            if (size == 0) return 0;
            file.seek(position);
            return file.read(buffer, offset, size);
        }

        @Override
        public long getSize() throws IOException {
            return file.length();
        }

        @Override
        public void close() throws IOException {
            file.close();
        }
    }
}
