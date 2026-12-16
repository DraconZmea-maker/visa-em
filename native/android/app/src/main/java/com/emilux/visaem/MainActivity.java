package com.emilux.visaem;

import android.Manifest;
import android.app.Activity;
import android.os.Bundle;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.view.Gravity;
import android.webkit.PermissionRequest;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.ConsoleMessage;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

public class MainActivity extends Activity {
    private static final String HOME = "https://draconzmea-maker.github.io/visa-em/";
    private static final int CAMERA_REQUEST = 7, FILE_REQUEST = 8;
    private WebView web;
    private FrameLayout root;
    private LinearLayout diagnostic;
    private TextView detail;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private String lastError = "";
    private int generation = 0;
    private boolean renderGone = false;
    private PermissionRequest pendingCamera;
    private ValueCallback<Uri[]> fileCallback;

    private boolean trusted(Uri uri) {
        return uri != null && "https".equals(uri.getScheme()) &&
            "draconzmea-maker.github.io".equals(uri.getHost()) && uri.getPath() != null &&
            uri.getPath().startsWith("/visa-em/");
    }

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        web = new WebView(this);
        web.setBackgroundColor(Color.rgb(19, 9, 24));
        web.getSettings().setJavaScriptEnabled(true);
        web.getSettings().setDomStorageEnabled(true);
        web.getSettings().setAllowFileAccess(true); // Bundled diagnostic fallback only.
        web.getSettings().setMediaPlaybackRequiresUserGesture(false);
        web.clearCache(true); // Keep localStorage and Supabase session.
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                Uri uri = request.getUrl();
                if (trusted(uri)) return false;
                if ("https".equals(uri.getScheme())) {
                    startActivity(new Intent(Intent.ACTION_VIEW, uri));
                }
                return true;
            }
            @Override public void onReceivedError(WebView view, WebResourceRequest request,
                android.webkit.WebResourceError error) {
                if (request.isForMainFrame()) showError("Ошибка сети: " + error.getDescription());
            }
            @Override public void onReceivedHttpError(WebView view, WebResourceRequest request,
                android.webkit.WebResourceResponse response) {
                if (request.isForMainFrame()) showError("Ошибка HTTP " + response.getStatusCode());
            }
            @Override public void onPageFinished(WebView view, String url) {
                // Unregister a stale PWA worker while preserving Auth localStorage.
                if (url.startsWith(HOME)) view.evaluateJavascript(
                    "navigator.serviceWorker?.getRegistrations().then(rs=>rs.forEach(r=>r.unregister())).catch(()=>{})", null);
                handler.postDelayed(() -> checkReady(false), 2000);
            }
            @Override public boolean onRenderProcessGone(WebView view,
                android.webkit.RenderProcessGoneDetail detail) {
                renderGone = true;
                root.removeView(view);
                view.destroy();
                showError("Веб-процесс завершился. Повторите загрузку.");
                return true;
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override public boolean onConsoleMessage(ConsoleMessage message) {
                if (message.messageLevel() == ConsoleMessage.MessageLevel.ERROR)
                    lastError = message.message() + " (" + message.sourceId() + ":" + message.lineNumber() + ")";
                return super.onConsoleMessage(message);
            }
            @Override public void onPermissionRequest(PermissionRequest request) {
                runOnUiThread(() -> {
                    if (!trusted(request.getOrigin()) || !java.util.Arrays.asList(request.getResources()).contains(PermissionRequest.RESOURCE_VIDEO_CAPTURE)) {
                        request.deny(); return;
                    }
                    pendingCamera = request;
                    if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
                        grantCamera();
                    } else requestPermissions(new String[]{Manifest.permission.CAMERA}, CAMERA_REQUEST);
                });
            }
            @Override public void onPermissionRequestCanceled(PermissionRequest request) {
                if (pendingCamera == request) pendingCamera = null;
            }
            @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback, FileChooserParams params) {
                if (fileCallback != null) fileCallback.onReceiveValue(null);
                fileCallback = callback;
                try { startActivityForResult(params.createIntent(), FILE_REQUEST); return true; }
                catch (Exception e) { fileCallback = null; return false; }
            }
        });
        root = new FrameLayout(this);
        root.setBackgroundColor(Color.rgb(19, 9, 24));
        root.addView(web, new FrameLayout.LayoutParams(-1, -1));
        diagnostic = new LinearLayout(this);
        diagnostic.setOrientation(LinearLayout.VERTICAL);
        diagnostic.setGravity(Gravity.CENTER);
        diagnostic.setPadding(30, 40, 30, 40);
        diagnostic.setBackgroundColor(Color.rgb(19, 9, 24));
        TextView title = new TextView(this);
        title.setText("Виза Эм");
        title.setTextSize(29);
        title.setTextColor(Color.rgb(239, 214, 161));
        title.setGravity(Gravity.CENTER);
        diagnostic.addView(title);
        detail = new TextView(this);
        detail.setText("Загрузка приложения…");
        detail.setTextSize(17);
        detail.setTextColor(Color.rgb(239, 214, 161));
        detail.setGravity(Gravity.CENTER);
        detail.setPadding(0, 24, 0, 24);
        diagnostic.addView(detail);
        Button retry = new Button(this);
        retry.setText("Повторить загрузку");
        retry.setOnClickListener(v -> loadRemote());
        diagnostic.addView(retry);
        retry.setTag("retry");
        Button local = new Button(this);
        local.setText("Открыть встроенную копию");
        local.setOnClickListener(v -> {
            generation++;
            showLoading("Открывается встроенная копия. Для проверки виз нужен сервер.");
            web.loadUrl("file:///android_asset/web/index.html");
            watch(generation);
        });
        diagnostic.addView(local);
        local.setTag("local");
        root.addView(diagnostic, new FrameLayout.LayoutParams(-1, -1));
        setContentView(root);
        loadRemote();
    }

    private void grantCamera() {
        if (pendingCamera != null) {
            pendingCamera.grant(new String[]{PermissionRequest.RESOURCE_VIDEO_CAPTURE});
            pendingCamera = null;
        }
    }

    @Override public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(requestCode, permissions, results);
        if (requestCode == CAMERA_REQUEST && pendingCamera != null) {
            if (results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED) grantCamera();
            else { pendingCamera.deny(); pendingCamera = null; }
        }
    }

    @Override protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == FILE_REQUEST && fileCallback != null) {
            fileCallback.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(resultCode, data));
            fileCallback = null;
        }
    }

    private void showLoading(String message) {
        diagnostic.setVisibility(View.VISIBLE);
        detail.setText(message);
        diagnostic.findViewWithTag("retry").setVisibility(View.GONE);
        diagnostic.findViewWithTag("local").setVisibility(View.GONE);
    }

    private void showError(String message) {
        diagnostic.setVisibility(View.VISIBLE);
        detail.setText(message + (lastError.isEmpty() ? "" : "\n\n" + lastError));
        diagnostic.findViewWithTag("retry").setVisibility(View.VISIBLE);
        diagnostic.findViewWithTag("local").setVisibility(View.VISIBLE);
    }

    private void loadRemote() {
        if (renderGone) { recreate(); return; }
        generation++;
        lastError = "";
        showLoading("Загрузка приложения…");
        web.clearCache(true);
        web.loadUrl(HOME);
        watch(generation);
    }

    private void watch(int current) {
        handler.postDelayed(() -> {
            if (generation == current && diagnostic.getVisibility() == View.VISIBLE) checkReady(true);
        }, 15000);
    }

    private void checkReady(boolean finalCheck) {
        if (diagnostic.getVisibility() != View.VISIBLE) return;
        web.evaluateJavascript("document.getElementById('root')?.children.length || 0", value -> {
            try {
                if (Integer.parseInt(value) > 0) diagnostic.setVisibility(View.GONE);
                else if (finalCheck) showError("Не удалось открыть интерфейс. Проверьте интернет и повторите загрузку.");
            } catch (Exception error) {
                if (finalCheck) showError("Ошибка JavaScript при запуске.");
            }
        });
    }

    @Override public void onBackPressed() {
        if (web.canGoBack()) web.goBack(); else super.onBackPressed();
    }

    @Override protected void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        if (pendingCamera != null) pendingCamera.deny();
        if (fileCallback != null) fileCallback.onReceiveValue(null);
        if (!renderGone) web.destroy();
        super.onDestroy();
    }
}
