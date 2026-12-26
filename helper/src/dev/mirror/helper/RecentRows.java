package dev.mirror.helper;

import java.io.IOException;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Reads what Android's content command prints about files, such as "Row: 0 _size=12, date_modified=1790000000, mime_type=image/jpeg, _data=/storage/a, b.jpg". */
final class RecentRows {
    private static final Pattern ROW = Pattern.compile("Row: \\d+ _size=(\\d{1,18}), date_modified=(\\d{1,12}), mime_type=([^,]*), _data=(/.*)");

    private RecentRows() {}

    static List<SharePhone.Recent> read(String output, int most) throws IOException {
        List<SharePhone.Recent> files = new ArrayList<>();
        for (String line : output.split("\n")) {
            Matcher row = ROW.matcher(line);
            if (!row.matches()) {
                if (files.isEmpty() && line.contains("Exception")) throw new IOException(line.trim());
                // The rest of a name with a line break, or a row that the output's limit cut off.
                continue;
            }
            Path path = Paths.get(row.group(4));
            if (isHidden(path)) continue;
            files.add(new SharePhone.Recent(path, row.group(3), Long.parseLong(row.group(1)), Long.parseLong(row.group(2)) * 1000));
            if (files.size() == most) break;
        }
        return files;
    }

    private static boolean isHidden(Path path) {
        for (Path name : path) if (name.toString().startsWith(".")) return true;
        return false;
    }
}
