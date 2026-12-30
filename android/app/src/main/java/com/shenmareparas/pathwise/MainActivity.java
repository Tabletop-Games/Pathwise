package com.shenmareparas.pathwise;

import android.Manifest;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.media.AudioAttributes;
import android.media.SoundPool;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.SystemClock;
import android.os.Vibrator;
import android.os.VibratorManager;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.provider.Settings;
import android.view.HapticFeedbackConstants;
import android.view.View;
import androidx.annotation.NonNull;
import com.google.android.gms.games.PlayGames;
import com.google.android.gms.games.PlayGamesSdk;
import com.google.android.gms.games.achievement.Achievement;
import com.google.android.gms.games.achievement.AchievementBuffer;
import io.flutter.FlutterInjector;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import android.util.Base64;
import android.content.res.AssetFileDescriptor;
import android.media.AudioFocusRequest;
import java.io.IOException;
import android.media.AudioManager;
import android.os.Handler;
import android.os.Looper;
import java.util.ArrayDeque;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyFactory;
import java.security.Signature;
import java.security.spec.X509EncodedKeySpec;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

public class MainActivity extends FlutterActivity {
    private static final int NOTIFICATION_PERMISSION_REQ = 941;
    private SoundPool soundPool;
    private final Map<String, Integer> soundIds = new HashMap<>();
    private MethodChannel notificationChannel;
    private MethodChannel.Result pendingPermissionResult;
    private String initialNotificationTap;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        updateOrientation(getResources().getConfiguration());
        captureNotificationIntent(getIntent(), false);
    }

    @Override
    public void onConfigurationChanged(@NonNull Configuration config) {
        super.onConfigurationChanged(config);
        updateOrientation(config);
    }

    private void updateOrientation(Configuration config) {
        // The shortest side stays stable on rotation but changes on unfolding.
        boolean compact = config.smallestScreenWidthDp > 0
                && config.smallestScreenWidthDp < 600;
        int orientation = compact && !isInMultiWindowMode()
                ? ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                : ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED;
        if (getRequestedOrientation() != orientation) {
            setRequestedOrientation(orientation);
        }
    }

    @Override
    protected void onNewIntent(@NonNull Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        captureNotificationIntent(intent, true);
    }

    private void captureNotificationIntent(Intent intent, boolean notifyFlutter) {
        if (intent == null || !NotificationHelper.ACTION_TAP.equals(intent.getAction())) return;
        String category = intent.getStringExtra(NotificationHelper.EXTRA_CATEGORY);
        String token = intent.getStringExtra(NotificationHelper.EXTRA_TAP_TOKEN);
        int id = intent.getIntExtra(NotificationHelper.EXTRA_ID, -1);
        if (category == null || category.isEmpty() || token == null || id < 0) return;
        if (!NotificationHelper.consumeTap(this, id, token)) return;
        intent.removeExtra(NotificationHelper.EXTRA_CATEGORY);
        intent.removeExtra(NotificationHelper.EXTRA_TAP_TOKEN);
        if (notifyFlutter && notificationChannel != null) {
            notificationChannel.invokeMethod("onNotificationTap", category);
        } else {
            initialNotificationTap = category;
        }
    }

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        CloudSaveChannel.register(engine, this);
        registerAudioChannel(engine);
        registerHapticsChannel(engine);
        registerNotificationChannel(engine);
        // Downloaded level packs live in the no-backup folder: they are public
        // data that is fetched again on a new device, and they must not count
        // against the player's cloud backup.
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "com.shenmareparas.pathwise/storage").setMethodCallHandler((call, result) -> {
            if ("catalogueDirectory".equals(call.method)) {
                result.success(getNoBackupFilesDir().getAbsolutePath());
            } else {
                result.notImplemented();
            }
        });

        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "com.shenmareparas.pathwise/commerce").setMethodCallHandler((call, result) -> {
            if (!call.method.equals("verifyPlayPurchase")) {
                result.notImplemented();
                return;
            }
            String key = call.argument("key");
            String data = call.argument("data");
            String signature = call.argument("signature");
            if (key == null || data == null || signature == null) {
                result.success(false);
                return;
            }
            try {
                var spec = new X509EncodedKeySpec(Base64.decode(key, Base64.DEFAULT));
                var verifier = Signature.getInstance("SHA1withRSA");
                verifier.initVerify(KeyFactory.getInstance("RSA").generatePublic(spec));
                verifier.update(data.getBytes(StandardCharsets.UTF_8));
                result.success(verifier.verify(Base64.decode(signature, Base64.DEFAULT)));
            } catch (GeneralSecurityException | IllegalArgumentException error) {
                result.success(false);
            }
        });
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "com.shenmareparas.pathwise/games").setMethodCallHandler((call, result) -> {
            if (getString(R.string.pathwise_games_project).equals("0")) {
                result.error("games_disabled", "Play Games is disabled in this build.", null);
                return;
            }
            try {
                PlayGamesSdk.initialize(this);
                var auth = PlayGames.getGamesSignInClient(this);
                switch (call.method) {
                    case "status":
                        auth.isAuthenticated().addOnCompleteListener(task -> result.success(
                                task.isSuccessful() && task.getResult().isAuthenticated()));
                        break;
                    case "signIn":
                        auth.signIn().addOnCompleteListener(task -> result.success(
                                task.isSuccessful() && task.getResult().isAuthenticated()));
                        break;
                    case "achievements":
                        PlayGames.getAchievementsClient(this).getAchievementsIntent()
                                .addOnCompleteListener(task -> {
                                    result.success(task.isSuccessful() && openGamesScreen(task.getResult(), 923));
                                });
                        break;
                    case "leaderboard":
                        String id = call.argument("id");
                        if (id == null || id.isEmpty()) {
                            result.success(false);
                            break;
                        }
                        PlayGames.getLeaderboardsClient(this).getLeaderboardIntent(id)
                                .addOnCompleteListener(task -> {
                                    result.success(task.isSuccessful() && openGamesScreen(task.getResult(), 924));
                                });
                        break;
                    case "loadAchievements":
                        loadAchievements(result);
                        break;
                    case "updateAchievement":
                        updateAchievement(call.argument("player"), call.argument("id"),
                                call.argument("steps"), result);
                        break;
                    case "submitScore":
                        String board = call.argument("id");
                        String score = call.argument("score");
                        if (board == null || board.isEmpty() || score == null ||
                                !score.matches("[1-9][0-9]{0,8}")) {
                            result.success(false);
                            break;
                        }
                        PlayGames.getLeaderboardsClient(this)
                                .submitScoreImmediate(board, Long.parseLong(score))
                                .addOnCompleteListener(task -> result.success(task.isSuccessful()));
                        break;
                    default:
                        result.notImplemented();
                }
            } catch (RuntimeException error) {
                result.error("games_unavailable", "Play Games could not be opened.", null);
            }
        });
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "com.shenmareparas.pathwise/share").setMethodCallHandler((call, result) -> {
            final String content = call.argument("content");
            if (content == null || content.isEmpty()) {
                result.success(false);
                return;
            }
            switch (call.method) {
                case "chooser":
                    result.success(open(Intent.createChooser(textIntent(content), "Share your result")));
                    break;
                case "whatsapp":
                    result.success(open(textIntent(content).setPackage("com.whatsapp")) ||
                            open(textIntent(content).setPackage("com.whatsapp.w4b")));
                    break;
                case "web":
                    final Uri uri = Uri.parse(content);
                    result.success("https".equals(uri.getScheme()) &&
                            open(new Intent(Intent.ACTION_VIEW, uri)));
                    break;
                default:
                    result.notImplemented();
            }
        });
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "com.shenmareparas.pathwise/clock").setMethodCallHandler((call, result) -> {
            if (call.method.equals("online")) {
                ConnectivityManager manager = getSystemService(ConnectivityManager.class);
                NetworkCapabilities network = manager == null ? null :
                        manager.getNetworkCapabilities(manager.getActiveNetwork());
                result.success(network != null &&
                        network.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED));
                return;
            }
            if (!call.method.equals("bootTime")) {
                result.notImplemented();
                return;
            }
            int boot = Settings.Global.getInt(getContentResolver(), "boot_count", -1);
            result.success(Arrays.asList(boot, SystemClock.elapsedRealtime()));
        });
    }

    private Intent textIntent(String text) {
        return new Intent(Intent.ACTION_SEND).setType("text/plain")
                .putExtra(Intent.EXTRA_TEXT, text);
    }

    private boolean open(Intent intent) {
        try {
            startActivity(intent);
            return true;
        } catch (ActivityNotFoundException | SecurityException error) {
            return false;
        }
    }

    private boolean openGamesScreen(Intent intent, int request) {
        try {
            startActivityForResult(intent, request);
            return true;
        } catch (ActivityNotFoundException | SecurityException error) {
            return false;
        }
    }

    private void loadAchievements(MethodChannel.Result result) {
        final var players = PlayGames.getPlayersClient(this);
        players.getCurrentPlayerId().addOnCompleteListener(player -> {
            if (!player.isSuccessful() || player.getResult() == null) {
                result.success(null);
                return;
            }
            PlayGames.getAchievementsClient(this).load(true).addOnCompleteListener(load -> {
                if (!load.isSuccessful() || load.getResult() == null) {
                    result.success(null);
                    return;
                }
                final Map<String, Object> progress = new HashMap<>();
                try (AchievementBuffer buffer = load.getResult().get()) {
                    if (buffer == null || load.getResult().isStale()) {
                        result.success(null);
                        return;
                    }
                    for (Achievement item : buffer) {
                        final boolean incremental = item.getType() == Achievement.TYPE_INCREMENTAL;
                        progress.put(item.getAchievementId(), Arrays.asList(
                                incremental ? item.getCurrentSteps() : 0,
                                incremental ? item.getTotalSteps() : 0,
                                item.getState() == Achievement.STATE_UNLOCKED));
                    }
                }
                final Map<String, Object> state = new HashMap<>();
                state.put("player", player.getResult());
                state.put("progress", progress);
                players.getCurrentPlayerId().addOnCompleteListener(current -> result.success(
                        current.isSuccessful() && player.getResult().equals(current.getResult())
                                ? state : null));
            });
        });
    }

    private void updateAchievement(String player, String id, String steps,
                                   MethodChannel.Result result) {
        if (player == null || id == null || id.isEmpty() ||
                (steps != null && !steps.matches("[1-9][0-9]{0,4}"))) {
            result.success(false);
            return;
        }
        PlayGames.getPlayersClient(this).getCurrentPlayerId().addOnCompleteListener(current -> {
            if (!current.isSuccessful() || !player.equals(current.getResult())) {
                result.success(false);
                return;
            }
            final var achievements = PlayGames.getAchievementsClient(this);
            final var update = steps == null ? achievements.unlockImmediate(id)
                    : achievements.setStepsImmediate(id, Integer.parseInt(steps));
            update.addOnCompleteListener(task -> result.success(task.isSuccessful()));
        });
    }

    private void registerAudioChannel(@NonNull FlutterEngine engine) {
        ensureSoundPool();
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "com.shenmareparas.pathwise/audio").setMethodCallHandler((call, result) -> {
            switch (call.method) {
                case "preload":
                    List<String> assets = call.argument("assets");
                    if (assets != null) {
                        ensureSoundPool();
                        final var loader = FlutterInjector.instance().flutterLoader();
                        for (String asset : assets) {
                            if (soundIds.containsKey(asset)) continue;
                            String key = loader.getLookupKeyForAsset(asset);
                            // Read uncompressed WAVs directly from this APK. A filename-only
                            // disk cache would keep playing previous versions after updates.
                            try (AssetFileDescriptor fd = getAssets().openFd(key)) {
                                int id = soundPool.load(fd, 1);
                                if (id != 0) {
                                    soundIds.put(asset, id);
                                }
                            } catch (IOException ignored) {
                            }
                        }
                    }
                    result.success(null);
                    break;
                case "play":
                    if (soundPool != null) {
                        String asset = call.argument("asset");
                        Double volArg = call.argument("volume");
                        Double rateArg = call.argument("rate");
                        Integer prioArg = call.argument("priority");
                        Integer id = asset == null ? null : soundIds.get(asset);
                        if (id != null) {
                            float vol = volArg == null ? 0.75f : volArg.floatValue();
                            float rate = rateArg == null ? 1.0f : rateArg.floatValue();
                            int prio = prioArg == null ? 1 : prioArg;
                            if (beginEffect()) {
                                int stream = soundPool.play(id, vol, vol, prio, 0, rate);
                                if (stream != 0) {
                                    if (streams.size() == 16) soundPool.stop(streams.removeFirst());
                                    streams.addLast(stream);
                                }
                            }
                        }
                    }
                    result.success(null);
                    break;
                case "pauseAll":
                    endEffects();
                    result.success(null);
                    break;
                case "resumeAll":
                    // Discard stale effects. Only a new play event should make sound.
                    result.success(null);
                    break;
                case "dispose":
                    endEffects();
                    if (soundPool != null) {
                        soundPool.release();
                        soundPool = null;
                        soundIds.clear();
                    }
                    result.success(null);
                    break;
                default:
                    result.notImplemented();
            }
        });
    }

    private final Handler audioHandler = new Handler(Looper.getMainLooper());
    private final ArrayDeque<Integer> streams = new ArrayDeque<>();
    private final Runnable releaseFocus = this::endEffects;
    private final AudioManager.OnAudioFocusChangeListener focusListener = this::focusChanged;
    private AudioFocusRequest focusRequest;
    private boolean focused;
    private boolean interrupted;
    private boolean resumed;

    private void stopStreams() {
        if (soundPool != null) {
            for (int stream : streams) soundPool.stop(stream);
        }
        streams.clear();
    }

    private void endEffects() {
        audioHandler.removeCallbacks(releaseFocus);
        stopStreams();
        if (focused || interrupted) {
            AudioManager manager = getSystemService(AudioManager.class);
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                manager.abandonAudioFocusRequest(focusRequest);
            } else {
                manager.abandonAudioFocus(focusListener);
            }
        }
        focused = interrupted = false;
    }

    private void focusChanged(int change) {
        if (!focused && !interrupted) return;
        if (change == AudioManager.AUDIOFOCUS_LOSS) {
            endEffects();
        } else if (change < 0) {
            interrupted = true;
            focused = false;
            stopStreams();
            audioHandler.removeCallbacks(releaseFocus);
        } else if (change == AudioManager.AUDIOFOCUS_GAIN) {
            // Release this short-lived request. Never replay the interrupted tail.
            endEffects();
        }
    }

    private boolean beginEffect() {
        if (!resumed || interrupted) return false;
        if (!focused) {
            AudioManager manager = getSystemService(AudioManager.class);
            int result = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                    ? manager.requestAudioFocus(focusRequest)
                    : manager.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC,
                            AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK);
            focused = result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
            if (!focused) return false;
        }
        // Share focus across rapid moves, then release after the longest one-shot.
        audioHandler.removeCallbacks(releaseFocus);
        audioHandler.postDelayed(releaseFocus, 1100);
        return true;
    }

    private void ensureSoundPool() {
        if (soundPool != null) return;
        AudioAttributes attrs = new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                    .setAudioAttributes(attrs)
                    .setWillPauseWhenDucked(true)
                    .setOnAudioFocusChangeListener(focusListener, audioHandler)
                    .build();
        }
        soundPool = new SoundPool.Builder()
                .setMaxStreams(4)
                .setAudioAttributes(attrs)
                .build();
    }

    private void registerHapticsChannel(@NonNull FlutterEngine engine) {
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "com.shenmareparas.pathwise/haptics").setMethodCallHandler((call, result) -> {
            if (!"trigger".equals(call.method)) {
                result.notImplemented();
                return;
            }
            if (!hasVibrator()) {
                result.success(false);
                return;
            }
            View view = getWindow() != null ? getWindow().getDecorView() : null;
            if (view == null) {
                result.success(false);
                return;
            }
            String kind = call.argument("kind");
            int constant = HapticFeedbackConstants.CLOCK_TICK;
            if ("light".equals(kind)) {
                constant = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M
                        ? HapticFeedbackConstants.CONTEXT_CLICK
                        : HapticFeedbackConstants.KEYBOARD_TAP;
            } else if ("medium".equals(kind)) {
                constant = HapticFeedbackConstants.KEYBOARD_TAP;
            } else if ("heavy".equals(kind)) {
                constant = HapticFeedbackConstants.LONG_PRESS;
            } else if ("confirm".equals(kind)) {
                constant = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
                        ? HapticFeedbackConstants.CONFIRM
                        : HapticFeedbackConstants.KEYBOARD_TAP;
            } else if ("reject".equals(kind)) {
                constant = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
                        ? HapticFeedbackConstants.REJECT
                        : HapticFeedbackConstants.LONG_PRESS;
            }
            result.success(view.performHapticFeedback(constant));
        });
    }

    private boolean hasVibrator() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            VibratorManager vm = getSystemService(VibratorManager.class);
            return vm != null && vm.getDefaultVibrator().hasVibrator();
        }
        Vibrator v = getSystemService(Vibrator.class);
        return v != null && v.hasVibrator();
    }

    private void registerNotificationChannel(@NonNull FlutterEngine engine) {
        NotificationHelper.ensureChannels(this);
        notificationChannel = new MethodChannel(
                engine.getDartExecutor().getBinaryMessenger(),
                "com.shenmareparas.pathwise/notifications");
        notificationChannel.setMethodCallHandler((call, result) -> {
            switch (call.method) {
                case "canPost":
                    result.success(NotificationHelper.canPostNotifications(this));
                    break;
                case "requestPermission":
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU
                            || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                                    == PackageManager.PERMISSION_GRANTED) {
                        result.success(NotificationHelper.canPostNotifications(this));
                    } else if (pendingPermissionResult != null) {
                        result.success(false);
                    } else {
                        pendingPermissionResult = result;
                        requestPermissions(
                                new String[]{Manifest.permission.POST_NOTIFICATIONS},
                                NOTIFICATION_PERMISSION_REQ
                        );
                    }
                    break;
                case "openSettings":
                    NotificationHelper.openNotificationSettings(this);
                    result.success(null);
                    break;
                case "schedule": {
                    Integer id = call.argument("id");
                    String channel = call.argument("channel");
                    String title = call.argument("title");
                    String body = call.argument("body");
                    String category = call.argument("category");
                    Number triggerAt = call.argument("triggerAt");
                    if (id != null && channel != null && title != null && body != null
                            && category != null && triggerAt != null) {
                        NotificationHelper.schedule(
                                this, id, channel, title, body, category, triggerAt.longValue());
                    }
                    result.success(null);
                    break;
                }
                case "showNow": {
                    Integer id = call.argument("id");
                    String channel = call.argument("channel");
                    String title = call.argument("title");
                    String body = call.argument("body");
                    String category = call.argument("category");
                    if (id != null && channel != null && title != null && body != null
                            && category != null) {
                        NotificationHelper.showNow(this, id, channel, title, body, category);
                    }
                    result.success(null);
                    break;
                }
                case "cancel": {
                    Integer id = call.argument("id");
                    if (id != null) NotificationHelper.cancel(this, id);
                    result.success(null);
                    break;
                }
                case "cancelAll":
                    NotificationHelper.cancelAll(this);
                    result.success(null);
                    break;
                case "consumeInitialTap":
                    String tap = initialNotificationTap;
                    initialNotificationTap = null;
                    result.success(tap);
                    break;
                default:
                    result.notImplemented();
            }
        });
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, @NonNull String[] permissions,
                                           @NonNull int[] grantResults) {
        if (requestCode == NOTIFICATION_PERMISSION_REQ && pendingPermissionResult != null) {
            boolean granted = grantResults.length > 0
                    && grantResults[0] == PackageManager.PERMISSION_GRANTED;
            pendingPermissionResult.success(granted && NotificationHelper.canPostNotifications(this));
            pendingPermissionResult = null;
            return;
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
    }

    @Override
    protected void onPause() {
        resumed = false;
        endEffects();
        super.onPause();
    }

    @Override
    protected void onResume() {
        super.onResume();
        resumed = true;
    }

    @Override
    protected void onDestroy() {
        endEffects();
        if (soundPool != null) {
            soundPool.release();
            soundPool = null;
            soundIds.clear();
        }
        super.onDestroy();
    }
}
