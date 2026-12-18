package tw.ynfly.rcsim;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInstaller;
import android.net.ConnectivityManager;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;

/**
 * 自動更新。
 * 遊戲內容（index.html 與 models/*.glb）放在 GitHub Release：rcsim-latest 只放一份 manifest.json，
 * 列出最新版號、所在的 release（rcsim-vN）與每個檔案的 sha256。
 * 只下載和 APK 內建版本不同的檔案，存到 files/game/vN/，全部驗證通過才啟用；下次開啟（或按「立即套用」）生效。
 * 若新內容需要較新的 App 外殼（manifest.shell.android 比自己大），改為下載新 APK，交給系統安裝確認。
 */
final class Updater {
    static final String BASE = "https://github.com/panshanyan/-/releases/download/";
    static final String MANIFEST = BASE + "rcsim-latest/manifest.json";
    static final long METERED_ASK = 3L << 20;   // 行動網路下超過 3 MB 先詢問

    private final Context ctx;
    private final File root;
    final JSONObject bundled;
    final int bundledV, shellMine;
    volatile int serving;                       // 目前網頁使用的版本資料夾（0＝APK 內建）
    volatile String state = "idle", shell = "none";
    volatile int latest, shellV;
    volatile long size, done;
    private volatile JSONObject pending;
    private File apk;
    private boolean busy;

    Updater(Context c) throws Exception {
        ctx = c.getApplicationContext();
        root = new File(ctx.getFilesDir(), "game");
        root.mkdirs();
        bundled = new JSONObject(readAll(ctx.getAssets().open("game/manifest.json")));
        bundledV = bundled.optInt("v");
        shellMine = bundled.getJSONObject("shell").optInt("android");
        serving = activeVersion();
        cleanup();
    }

    int current() { return serving > 0 ? serving : bundledV; }

    /** 已下載且比 APK 內建新的版本；沒有則 0 */
    int activeVersion() {
        try {
            int a = Integer.parseInt(readAll(new FileInputStream(new File(root, "active"))).trim());
            if (a > bundledV && new File(root, "v" + a + "/manifest.json").exists()) return a;
        } catch (Exception ignored) { }
        return 0;
    }

    /** 給網頁讀檔：優先用已下載的新版，其餘用 APK 內建 */
    InputStream open(String path) throws IOException {
        if (path.contains("..")) throw new IOException("bad path");
        int s = serving;
        if (s > 0) {
            File f = new File(root, "v" + s + "/" + path);
            if (f.isFile()) return new FileInputStream(f);
        }
        return ctx.getAssets().open("game/" + path);
    }

    String status() {
        try {
            JSONObject o = new JSONObject();
            o.put("cur", current()); o.put("latest", latest); o.put("state", state);
            o.put("size", size); o.put("done", done); o.put("shell", shell); o.put("shellV", shellV);
            return o.toString();
        } catch (Exception e) { return "{}"; }
    }

    /** 背景檢查；force＝使用者按了「下載」（行動網路也下載） */
    void checkAsync(boolean force) {
        synchronized (this) { if (busy) return; busy = true; }
        new Thread(() -> {
            try { check(force); } catch (Exception e) { state = "idle"; }
            finally { synchronized (this) { busy = false; } }
        }, "rcsim-update").start();
    }

    private void check(boolean force) throws Exception {
        JSONObject m = force && pending != null ? pending : new JSONObject(new String(fetch(MANIFEST), "UTF-8"));
        int v = m.getInt("v");
        latest = v;
        int needShell = m.getJSONObject("shell").optInt("android");
        if (needShell > shellMine) { fetchApk(m, needShell); return; }
        if (v <= current()) { state = "idle"; return; }
        if (activeVersion() >= v) { state = "ready"; return; }

        // 算出要下載的檔案：和 APK 內建相同的不用；目前資料夾裡已有相同內容的直接複製
        JSONObject have = fileHashes(bundled), cur = serving > 0 ? fileHashes(new JSONObject(readAll(new FileInputStream(new File(root, "v" + serving + "/manifest.json"))))) : new JSONObject();
        JSONArray files = m.getJSONArray("files");
        long need = 0;
        for (int i = 0; i < files.length(); i++) {
            JSONObject f = files.getJSONObject(i);
            String h = f.getString("h"), p = f.getString("p");
            if (!h.equals(have.optString(p)) && !h.equals(cur.optString(p))) need += f.getLong("s");
        }
        size = need; done = 0;
        if (need > METERED_ASK && !force && isMetered()) { pending = m; state = "available"; return; }

        state = "downloading";
        File tmp = new File(root, "tmp" + v);
        deleteTree(tmp); tmp.mkdirs();
        for (int i = 0; i < files.length(); i++) {
            JSONObject f = files.getJSONObject(i);
            String h = f.getString("h"), p = f.getString("p");
            if (h.equals(have.optString(p))) continue;                      // 用 APK 內建
            File out = new File(tmp, p);
            out.getParentFile().mkdirs();
            if (h.equals(cur.optString(p))) { copy(new FileInputStream(new File(root, "v" + serving + "/" + p)), out, null); continue; }
            String got = get(BASE + m.getString("tag") + "/" + Uri.encode(f.getString("a")), out, this::progress);
            if (!h.equals(got)) { deleteTree(tmp); throw new IOException("hash " + p); }
        }
        write(new File(tmp, "manifest.json"), m.toString());
        File dst = new File(root, "v" + v);
        deleteTree(dst);
        if (!tmp.renameTo(dst)) throw new IOException("rename");
        write(new File(root, "active"), String.valueOf(v));
        pending = null;
        state = "ready";
        cleanup();
    }

    private void progress(long n) { done += n; }

    /** 套用已下載的新版（重新載入網頁前呼叫） */
    void apply() { serving = activeVersion(); cleanup(); }

    // ---------- 外殼（APK）更新 ----------
    private void fetchApk(JSONObject m, int need) throws Exception {
        shellV = need;
        String name = m.optString("apk"), hash = m.optString("apkHash");
        if (name.isEmpty()) { state = "idle"; return; }
        File f = new File(ctx.getCacheDir(), "update-" + need + ".apk");
        if (f.isFile() && hash.equals(sha256(new FileInputStream(f)))) { apk = f; shell = "ready"; state = "idle"; return; }
        if (!isMetered() || pendingShellOk) {
            shell = "downloading"; size = m.optLong("apkSize"); done = 0;
            String got = get(BASE + m.getString("tag") + "/" + Uri.encode(name), f, this::progress);
            if (!hash.isEmpty() && !hash.equals(got)) { f.delete(); shell = "none"; throw new IOException("apk hash"); }
            apk = f; shell = "ready";
        } else shell = "available";   // 行動網路：等使用者按「下載」
        state = "idle";
    }
    private volatile boolean pendingShellOk;

    /** 使用者按「安裝」：交給系統的安裝確認（第一次會先請使用者允許此 App 安裝程式） */
    void installApk(Activity a) {
        if (apk == null || !apk.isFile()) { pendingShellOk = true; checkAsync(true); return; }
        if (Build.VERSION.SDK_INT >= 26 && !a.getPackageManager().canRequestPackageInstalls()) {
            a.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + a.getPackageName())));
            return;
        }
        new Thread(() -> {
            try {
                PackageInstaller pi = a.getPackageManager().getPackageInstaller();
                PackageInstaller.SessionParams sp = new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
                int id = pi.createSession(sp);
                try (PackageInstaller.Session s = pi.openSession(id)) {
                    try (OutputStream out = s.openWrite("rcsim", 0, apk.length()); InputStream in = new FileInputStream(apk)) {
                        byte[] b = new byte[1 << 16]; int n;
                        while ((n = in.read(b)) > 0) out.write(b, 0, n);
                        s.fsync(out);
                    }
                    Intent i = new Intent(a, MainActivity.class).setAction(MainActivity.ACTION_INSTALL);
                    int fl = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0);
                    s.commit(PendingIntent.getActivity(a, id, i, fl).getIntentSender());
                }
            } catch (Exception e) { shell = "ready"; }
        }, "rcsim-install").start();
    }

    // ---------- 工具 ----------
    private boolean isMetered() {
        try { return ((ConnectivityManager) ctx.getSystemService(Context.CONNECTIVITY_SERVICE)).isActiveNetworkMetered(); }
        catch (Exception e) { return true; }
    }

    private static JSONObject fileHashes(JSONObject man) throws Exception {
        JSONObject o = new JSONObject(); JSONArray a = man.getJSONArray("files");
        for (int i = 0; i < a.length(); i++) o.put(a.getJSONObject(i).getString("p"), a.getJSONObject(i).getString("h"));
        return o;
    }

    interface Progress { void add(long n); }

    /** 下載到檔案，回傳 sha256 */
    private static String get(String url, File out, Progress pr) throws Exception {
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setConnectTimeout(15000); c.setReadTimeout(30000); c.setInstanceFollowRedirects(true);
        c.setRequestProperty("Cache-Control", "no-cache");
        try {
            if (c.getResponseCode() != 200) throw new IOException("HTTP " + c.getResponseCode() + " " + url);
            return copy(c.getInputStream(), out, pr);
        } finally { c.disconnect(); }
    }

    /** 下載小檔（版本清單）到記憶體 */
    private static byte[] fetch(String url) throws Exception {
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setConnectTimeout(15000); c.setReadTimeout(30000); c.setUseCaches(false);
        try {
            if (c.getResponseCode() != 200) throw new IOException("HTTP " + c.getResponseCode());
            ByteArrayOutputStream bo = new ByteArrayOutputStream();
            byte[] buf = new byte[8192]; int n;
            try (InputStream in = c.getInputStream()) { while ((n = in.read(buf)) > 0) bo.write(buf, 0, n); }
            return bo.toByteArray();
        } finally { c.disconnect(); }
    }

    private static String copy(InputStream in, File out, Progress pr) throws Exception {
        MessageDigest md = MessageDigest.getInstance("SHA-256");
        try (InputStream i = in; OutputStream o = new FileOutputStream(out)) {
            byte[] b = new byte[1 << 16]; int n;
            while ((n = i.read(b)) > 0) { o.write(b, 0, n); md.update(b, 0, n); if (pr != null) pr.add(n); }
        }
        return hex(md.digest());
    }

    private static String sha256(InputStream in) throws Exception {
        MessageDigest md = MessageDigest.getInstance("SHA-256");
        try (InputStream i = in) { byte[] b = new byte[1 << 16]; int n; while ((n = i.read(b)) > 0) md.update(b, 0, n); }
        return hex(md.digest());
    }

    private static String hex(byte[] d) { StringBuilder s = new StringBuilder(); for (byte x : d) s.append(String.format("%02x", x)); return s.toString(); }

    static String readAll(InputStream in) throws IOException {
        try (InputStream i = in) { ByteArrayOutputStream b = new ByteArrayOutputStream(); byte[] buf = new byte[8192]; int n; while ((n = i.read(buf)) > 0) b.write(buf, 0, n); return b.toString("UTF-8"); }
    }

    private static void write(File f, String s) throws IOException { try (OutputStream o = new FileOutputStream(f)) { o.write(s.getBytes("UTF-8")); } }

    /** 只留目前使用中與已下載待套用的版本 */
    private void cleanup() {
        int keepA = serving, keepB = activeVersion();
        File[] fs = root.listFiles();
        if (fs == null) return;
        for (File f : fs) {
            String n = f.getName();
            if (!f.isDirectory()) continue;
            if (n.equals("v" + keepA) || n.equals("v" + keepB) || (busy && n.startsWith("tmp"))) continue;
            deleteTree(f);
        }
    }

    private static void deleteTree(File f) {
        File[] k = f.listFiles();
        if (k != null) for (File c : k) deleteTree(c);
        f.delete();
    }
}
