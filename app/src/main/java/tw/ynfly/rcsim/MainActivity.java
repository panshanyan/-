package tw.ynfly.rcsim;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInstaller;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.InputDevice;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import java.io.InputStream;
import java.util.HashMap;
import java.util.Map;

public class MainActivity extends Activity {
    // 遊戲檔案以這個 https 網址提供（由 shouldInterceptRequest 讀 APK 內建或已下載的新版）
    static final String HOST = "appassets.androidplatform.net", GAME = "https://" + HOST + "/game/index.html";
    static final String ACTION_INSTALL = "tw.ynfly.rcsim.INSTALL";
    private WebView web;
    private Updater upd;
    private SharedPreferences prefs;
    private long lastSend = 0, lastCheck = 0;
    // 傳給網頁的軸順序：X,Y,Z,RX,RY,RZ,THROTTLE,RUDDER,GAS,BRAKE,HAT_X,HAT_Y
    private static final int[] AXES = {
        MotionEvent.AXIS_X, MotionEvent.AXIS_Y, MotionEvent.AXIS_Z,
        MotionEvent.AXIS_RX, MotionEvent.AXIS_RY, MotionEvent.AXIS_RZ,
        MotionEvent.AXIS_THROTTLE, MotionEvent.AXIS_RUDDER,
        MotionEvent.AXIS_GAS, MotionEvent.AXIS_BRAKE,
        MotionEvent.AXIS_HAT_X, MotionEvent.AXIS_HAT_Y
    };

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_FULLSCREEN);
        if (Build.VERSION.SDK_INT >= 28) {
            getWindow().getAttributes().layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
        }
        web = new WebView(this);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        web.setBackgroundColor(0xFF000000);
        prefs = getSharedPreferences("rcsim", MODE_PRIVATE);
        try { upd = new Updater(this); } catch (Exception e) { upd = null; }
        web.setWebViewClient(new Client());
        web.addJavascriptInterface(new Bridge(), "RCNative");
        setContentView(web);
        // 舊版從 file:// 載入，設定存在那邊：第一次先開搬移頁讀出來，再進遊戲
        web.loadUrl(prefs.getBoolean("migrated", false) ? GAME : "file:///android_asset/migrate.html");
        hideSystemUi();
        check();
        handleInstall(getIntent());
    }

    private void hideSystemUi() {
        getWindow().getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
            | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
            | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN);
    }

    @Override
    public void onWindowFocusChanged(boolean focus) {
        super.onWindowFocusChanged(focus);
        if (focus) hideSystemUi();
    }

    // USB 遙控器（搖桿模式）／手把 → 傳給網頁
    @Override
    public boolean dispatchGenericMotionEvent(MotionEvent ev) {
        int src = ev.getSource();
        if ((src & InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK
                && ev.getAction() == MotionEvent.ACTION_MOVE) {
            long now = SystemClock.uptimeMillis();
            if (now - lastSend >= 8) {
                lastSend = now;
                StringBuilder sb = new StringBuilder("window.__rcAxes&&__rcAxes([");
                for (int i = 0; i < AXES.length; i++) {
                    if (i > 0) sb.append(',');
                    sb.append(String.format(java.util.Locale.US, "%.4f", ev.getAxisValue(AXES[i])));
                }
                InputDevice d = ev.getDevice();
                String name = d != null ? d.getName().replace("\\", "").replace("'", "") : "";
                sb.append("],'").append(name).append("')");
                web.evaluateJavascript(sb.toString(), null);
            }
            return true;
        }
        return super.dispatchGenericMotionEvent(ev);
    }

    @Override
    protected void onPause() { super.onPause(); web.evaluateJavascript("window.__pause&&__pause()", null); web.onPause(); }

    @Override
    protected void onResume() { super.onResume(); web.onResume(); hideSystemUi(); check(); }

    /** 每 30 分鐘最多檢查一次更新 */
    private void check() {
        long now = SystemClock.elapsedRealtime();
        if (upd != null && (lastCheck == 0 || now - lastCheck > 30 * 60 * 1000L)) { lastCheck = now; upd.checkAsync(false); }
    }

    @Override
    protected void onNewIntent(Intent i) { super.onNewIntent(i); handleInstall(i); }

    /** 系統安裝程式回報：需要使用者確認時打開確認畫面 */
    private void handleInstall(Intent i) {
        if (i == null || !ACTION_INSTALL.equals(i.getAction())) return;
        if (i.getIntExtra(PackageInstaller.EXTRA_STATUS, -99) == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            Intent c = i.getParcelableExtra(Intent.EXTRA_INTENT);
            if (c != null) startActivity(c);
        }
    }

    private static final Map<String, String> MIME = new HashMap<>();
    static {
        MIME.put("html", "text/html"); MIME.put("js", "text/javascript"); MIME.put("json", "application/json");
        MIME.put("glb", "model/gltf-binary"); MIME.put("png", "image/png"); MIME.put("jpg", "image/jpeg");
    }

    private class Client extends WebViewClient {
        @Override
        public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest req) {
            Uri u = req.getUrl();
            if (!HOST.equals(u.getHost()) || u.getPath() == null || !u.getPath().startsWith("/game/")) return null;
            String p = u.getPath().substring(6);
            if (p.isEmpty()) p = "index.html";
            String ext = p.substring(p.lastIndexOf('.') + 1), mime = MIME.containsKey(ext) ? MIME.get(ext) : "application/octet-stream";
            Map<String, String> h = new HashMap<>();
            h.put("Cache-Control", "no-cache"); h.put("Access-Control-Allow-Origin", "*");
            try {
                InputStream in = upd != null ? upd.open(p) : getAssets().open("game/" + p);
                return new WebResourceResponse(mime, mime.startsWith("text") ? "utf-8" : null, 200, "OK", h, in);
            } catch (Exception e) {
                return new WebResourceResponse("text/plain", "utf-8", 404, "Not Found", h, null);
            }
        }

        @Override
        public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest req) {
            Uri u = req.getUrl();
            if (HOST.equals(u.getHost()) || "file".equals(u.getScheme())) return false;
            try { startActivity(new Intent(Intent.ACTION_VIEW, u)); } catch (Exception ignored) { }
            return true;
        }
    }

    /** 給網頁呼叫：window.RCNative */
    private class Bridge {
        @JavascriptInterface public String status() { return upd != null ? upd.status() : "{}"; }
        @JavascriptInterface public void startUpdate() { if (upd != null) upd.checkAsync(true); }
        @JavascriptInterface public void apply() { runOnUiThread(() -> { if (upd != null) upd.apply(); web.loadUrl(GAME); }); }
        @JavascriptInterface public void installShell() { if (upd != null) runOnUiThread(() -> upd.installApk(MainActivity.this)); }
        @JavascriptInterface public String legacy() { return prefs.getString("legacy", ""); }
        @JavascriptInterface public void saveLegacy(String json) {
            prefs.edit().putString("legacy", json).putBoolean("migrated", true).apply();
            runOnUiThread(() -> web.loadUrl(GAME));
        }
    }

    @Override
    public void onBackPressed() {
        web.evaluateJavascript("window.__back?__back():'exit'",
            v -> { if (v != null && v.contains("exit")) finish(); });
    }
}
