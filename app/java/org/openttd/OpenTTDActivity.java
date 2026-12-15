package org.openttd;

import android.content.pm.ActivityInfo;
import android.os.Build;
import android.os.Bundle;
import android.util.Log;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;

import org.libsdl.app.SDLActivity;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;

/**
 * OpenTTD for Android.
 *
 * SDLActivity 负责窗口、输入、音频和加载 libmain.so；
 * 这里只做一件事：首次启动时把 APK 里的 baseset（字体、openttd.grf、OpenGFX 等）
 * 解压到应用私有目录，供 OpenTTD 的文件系统读取。
 */
public class OpenTTDActivity extends SDLActivity {
    private static final String TAG = "OpenTTD";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        final Thread.UncaughtExceptionHandler prev = Thread.getDefaultUncaughtExceptionHandler();
        Thread.setDefaultUncaughtExceptionHandler((t, e) -> {
            Log.e(TAG, "uncaught exception in " + t.getName(), e);
            if (prev != null) prev.uncaughtException(t, e);
        });

        /*
         * 主目录放在外部私有目录 Android/data/org.openttd/files，和 pelya 版一致：
         * baseset、启动日志、崩溃日志、存档都在这里，用文件管理器就能看到。
         * 外部目录不可用时退回内部私有目录。
         */
        File home = getExternalFilesDir(null);
        if (home == null) home = getFilesDir();

        /* 把实际主目录写给 native（unix_main.cpp 读它来设 HOME）。 */
        try (FileOutputStream fos = new FileOutputStream(new File(getFilesDir(), ".home_dir"))) {
            fos.write(home.getAbsolutePath().getBytes(java.nio.charset.StandardCharsets.UTF_8));
        } catch (IOException e) {
            Log.w(TAG, "cannot record home dir", e);
        }

        File dataDir = new File(home, ".local/share/openttd");
        File baseset = new File(dataDir, "baseset");
        File lang = new File(dataDir, "lang");
        File soundfont = new File(dataDir, "soundfont");
        Log.i(TAG, "home=" + home.getAbsolutePath() + " data=" + dataDir.getAbsolutePath());

        /* OpenTTD 16.0 的界面文本不再编进二进制，启动时必须找到 lang/*.lng。 */
        ensureAssetDir("baseset", baseset, "openttd.grf", "3");
        ensureAssetDir("lang", lang, "english.lng", "3");
        ensureAssetDir("soundfont", soundfont, "TimGM6mb.sf2", "1");

        if (!new File(baseset, "opengfx-7.1/opengfx.obg").exists()) {
            Log.e(TAG, "opengfx.obg missing after extraction, dir=" + baseset.getAbsolutePath());
        }
        if (!new File(lang, "english.lng").exists()) {
            Log.e(TAG, "english.lng missing after extraction, dir=" + lang.getAbsolutePath());
        }

        super.onCreate(savedInstanceState);

        /* 锁定横屏：SDL 会根据窗口宽高重设 requestedOrientation，这里强制覆盖。 */
        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
        applyFullscreen();
    }

    /** SDL 在窗口创建/调整时会调用它，默认在 resizable 情况下允许竖屏，这里一律锁横屏。 */
    @Override
    public void setOrientationBis(int w, int h, boolean resizable, String hint) {
        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
    }

    @Override
    protected void onResume() {
        super.onResume();
        applyFullscreen();
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) applyFullscreen();
    }

    /**
     * 隐藏状态栏和导航栏（沉浸式全屏），让游戏画面铺满整个屏幕，
     * 避免底部信息栏被系统导航栏遮挡。从边缘滑动可临时唤出系统栏。
     */
    private void applyFullscreen() {
        Window window = getWindow();
        if (window == null) return;

        if (Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false);
            WindowInsetsController controller = window.getInsetsController();
            if (controller != null) {
                controller.hide(WindowInsets.Type.statusBars() | WindowInsets.Type.navigationBars());
                controller.setSystemBarsBehavior(
                        WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            }
        } else {
            int flags = View.SYSTEM_UI_FLAG_FULLSCREEN
                    | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                    | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                    | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                    | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                    | View.SYSTEM_UI_FLAG_LAYOUT_STABLE;
            window.getDecorView().setSystemUiVisibility(flags);
            window.addFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
        }

        if (Build.VERSION.SDK_INT >= 28) {
            WindowManager.LayoutParams lp = window.getAttributes();
            lp.layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            window.setAttributes(lp);
        }
    }

    /**
     * 首次启动（或资源版本变化）时把 assets 里的目录解压到目标位置。
     * version 变化会强制重新解压并覆盖旧文件，避免旧版残留的坏文件。
     */
    private void ensureAssetDir(String assetPath, File dest, String marker, String version) {
        File versionFile = new File(dest, ".assets_version");
        String current = null;
        if (new File(dest, marker).exists() && versionFile.exists()) {
            try {
                current = new String(java.nio.file.Files.readAllBytes(versionFile.toPath()),
                        java.nio.charset.StandardCharsets.UTF_8).trim();
            } catch (IOException e) {
                Log.w(TAG, "cannot read version file", e);
            }
        }
        if (version.equals(current)) return;
        long start = System.currentTimeMillis();
        Log.i(TAG, "extracting " + assetPath + " (version " + version + ") ...");
        extractAssetDir(assetPath, dest);
        try {
            java.nio.file.Files.write(versionFile.toPath(),
                    version.getBytes(java.nio.charset.StandardCharsets.UTF_8));
        } catch (IOException e) {
            Log.w(TAG, "cannot write version file", e);
        }
        Log.i(TAG, assetPath + " extracted in " + (System.currentTimeMillis() - start) + " ms");
    }

    /** 递归复制 assets 下的目录。 */
    private void extractAssetDir(String assetPath, File dest) {
        try {
            String[] items = getAssets().list(assetPath);
            if (items == null) return;
            if (!dest.exists() && !dest.mkdirs()) {
                Log.e(TAG, "cannot create " + dest);
                return;
            }
            for (String item : items) {
                String childAsset = assetPath + "/" + item;
                String[] children = getAssets().list(childAsset);
                File child = new File(dest, item);
                if (children != null && children.length > 0) {
                    extractAssetDir(childAsset, child);
                } else {
                    copyAssetFile(childAsset, child);
                }
            }
        } catch (IOException e) {
            Log.e(TAG, "failed to extract " + assetPath, e);
        }
    }

    private void copyAssetFile(String assetPath, File dest) throws IOException {
        File parent = dest.getParentFile();
        if (parent != null && !parent.exists()) parent.mkdirs();
        try (InputStream in = getAssets().open(assetPath);
             OutputStream out = new FileOutputStream(dest)) {
            byte[] buf = new byte[128 * 1024];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
        }
        Log.d(TAG, "extracted " + assetPath + " -> " + dest);
    }
}
