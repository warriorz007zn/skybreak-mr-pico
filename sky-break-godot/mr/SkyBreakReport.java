package com.warriorz007zn.skybreakmr;

import android.app.Activity;
import android.content.ContentResolver;
import android.content.ContentUris;
import android.content.ContentValues;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.net.Uri;
import android.os.Environment;
import android.provider.MediaStore;
import android.provider.MediaStore.Downloads;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

/** One app-owned text file in Downloads on Android 10+. No storage permission. */
public final class SkyBreakReport {
    private static final String NAME = "SkyBreak-MR.txt";
    private static final String FOLDER = Environment.DIRECTORY_DOWNLOADS + "/";
    private static final long MAX_BYTES = 4L * 1024 * 1024;
    private static final Uri COLLECTION = Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY);

    private SkyBreakReport() {}

    // Called from Godot at a break in play. Return the real location, including
    // any suffix Android assigned when another file already occupied the name.
    public static String save(Activity activity, String text) {
        byte[] data = text.getBytes(StandardCharsets.UTF_8);
        try {
            return saveDownload(activity, data);
        } catch (IOException | RuntimeException unavailable) {
            // A restricted media provider must not lose the completed run.
            try {
                File dir = activity.getExternalFilesDir(null);
                if (dir == null) return "";
                File file = new File(dir, NAME);
                try (OutputStream out = new FileOutputStream(file, file.length() + data.length <= MAX_BYTES)) {
                    out.write(data);
                }
                return "Android/data/" + activity.getPackageName() + "/files/" + NAME;
            } catch (IOException | RuntimeException failed) {
                return "";
            }
        }
    }

    private static String saveDownload(Activity activity, byte[] data) throws IOException {
        ContentResolver resolver = activity.getContentResolver();
        SharedPreferences prefs = activity.getSharedPreferences("local_report", Activity.MODE_PRIVATE);
        long id = prefs.getLong("download_id", -1);
        Uri file = id < 0 ? null : ContentUris.withAppendedId(COLLECTION, id);
        String name = prefs.getString("download_name", NAME);
        long size = 0;
        if (file != null) {
            String[] columns = {Downloads.DISPLAY_NAME, Downloads.RELATIVE_PATH, Downloads.SIZE,
                                Downloads.OWNER_PACKAGE_NAME};
            try (Cursor row = resolver.query(file, columns, null, null, null)) {
                if (row != null && row.moveToFirst() && name.equals(row.getString(0))
                        && FOLDER.equals(row.getString(1)) && activity.getPackageName().equals(row.getString(3))) {
                    size = row.getLong(2);
                } else {
                    file = null; // Never follow a moved, renamed or replaced file.
                }
            }
        }
        boolean create = file == null;
        ContentValues values = new ContentValues();
        if (create) {
            values.put(Downloads.DISPLAY_NAME, NAME);
            values.put(Downloads.MIME_TYPE, "text/plain");
            values.put(Downloads.RELATIVE_PATH, FOLDER);
            values.put(Downloads.IS_PENDING, 1);
            file = resolver.insert(COLLECTION, values);
            if (file == null) throw new IOException("Downloads unavailable");
        }
        try {
            String mode = !create && size + data.length <= MAX_BYTES ? "wa" : "wt";
            try (OutputStream out = resolver.openOutputStream(file, mode)) {
                if (out == null) throw new IOException("Cannot open report");
                out.write(data);
            }
            if (create) {
                values.clear();
                values.put(Downloads.IS_PENDING, 0);
                if (resolver.update(file, values, null, null) != 1) throw new IOException("Not published");
                try (Cursor row = resolver.query(file, new String[]{Downloads.DISPLAY_NAME}, null, null, null)) {
                    if (row != null && row.moveToFirst()) name = row.getString(0);
                }
                prefs.edit().putLong("download_id", ContentUris.parseId(file)).putString("download_name", name).apply();
            }
            return FOLDER + name;
        } catch (IOException | RuntimeException failure) {
            if (create) resolver.delete(file, null, null);
            throw failure;
        }
    }
}
