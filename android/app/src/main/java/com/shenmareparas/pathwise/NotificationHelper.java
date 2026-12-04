package com.shenmareparas.pathwise;

import android.Manifest;
import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;
import android.provider.Settings;
import org.json.JSONException;
import org.json.JSONObject;
import java.util.Calendar;
import java.util.Iterator;
import java.util.TimeZone;
import java.util.UUID;

final class NotificationHelper {
    static final String EXTRA_CATEGORY = "pathwise_notification_category";
    static final String EXTRA_ID = "pathwise_notification_id";
    static final String EXTRA_CHANNEL = "pathwise_notification_channel";
    static final String EXTRA_TITLE = "pathwise_notification_title";
    static final String EXTRA_BODY = "pathwise_notification_body";

    static final String CHANNEL_DAILY = "pathwise_daily";
    static final String CHANNEL_STREAK = "pathwise_streak";
    static final String CHANNEL_INVITES = "pathwise_invites";

    static final String ACTION_TAP = "com.shenmareparas.pathwise.NOTIFICATION_TAP";
    static final String EXTRA_TAP_TOKEN = "tapToken";
    static final String EXTRA_TRIGGER_AT = "triggerAt";

    private static final String TAP_PREFS = "pathwise_notification_taps";

    private static final String PREFS = "pathwise_scheduled_notifications";

    private NotificationHelper() {}

    static void ensureChannels(Context context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager == null) return;
        manager.createNotificationChannel(new NotificationChannel(
                "pathwise_content", "New campaign puzzles", NotificationManager.IMPORTANCE_LOW
        ));
        manager.createNotificationChannel(new NotificationChannel(
                "pathwise_rewards", "Rewards", NotificationManager.IMPORTANCE_LOW
        ));
        manager.createNotificationChannel(new NotificationChannel(
                CHANNEL_DAILY,
                "Daily Challenge Reminders",
                NotificationManager.IMPORTANCE_DEFAULT
        ));
        manager.createNotificationChannel(new NotificationChannel(
                CHANNEL_STREAK,
                "Streak Reminders",
                NotificationManager.IMPORTANCE_DEFAULT
        ));
        manager.createNotificationChannel(new NotificationChannel(
                CHANNEL_INVITES,
                "Puzzle Invitations",
                NotificationManager.IMPORTANCE_LOW
        ));
    }

    static boolean canPostNotifications(Context context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                    != PackageManager.PERMISSION_GRANTED) {
                return false;
            }
        }
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        return manager == null || manager.areNotificationsEnabled();
    }

    static void openNotificationSettings(Context context) {
        Intent intent = new Intent();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            intent.setAction(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, context.getPackageName());
        } else {
            intent.setAction(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                    .setData(android.net.Uri.fromParts("package", context.getPackageName(), null));
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            context.startActivity(intent);
        } catch (RuntimeException ignored) {
        }
    }

    static void schedule(
            Context context,
            int id,
            String channel,
            String title,
            String body,
            String category,
            long triggerAtMillis
    ) {
        ensureChannels(context);
        long now = System.currentTimeMillis();
        if (triggerAtMillis <= now) {
            return;
        }
        AlarmManager alarms = context.getSystemService(AlarmManager.class);
        if (alarms == null) return;
        PendingIntent pending = alarmIntent(context, id, channel, title, body, category, triggerAtMillis);
        alarms.cancel(pending);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pending);
        } else {
            alarms.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pending);
        }
        saveScheduled(context, id, channel, title, body, category, triggerAtMillis);
    }

    static void cancel(Context context, int id) {
        AlarmManager alarms = context.getSystemService(AlarmManager.class);
        if (alarms != null) {
            alarms.cancel(alarmIntent(context, id, CHANNEL_DAILY, "", "", "", 0));
        }
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager != null) {
            manager.cancel(id);
        }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .remove(String.valueOf(id))
                .apply();
    }

    static void cancelAll(Context context) {
        SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        for (String key : prefs.getAll().keySet()) {
            try {
                cancel(context, Integer.parseInt(key));
            } catch (NumberFormatException ignored) {
            }
        }
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager != null) {
            manager.cancelAll();
        }
    }

    static void restoreScheduled(Context context, boolean afterBoot) {
        ensureChannels(context);
        SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        long now = System.currentTimeMillis();
        Iterator<String> keys = prefs.getAll().keySet().iterator();
        while (keys.hasNext()) {
            String key = keys.next();
            String raw = prefs.getString(key, null);
            if (raw == null) continue;
            try {
                JSONObject json = new JSONObject(raw);
                int id = json.getInt("id");
                long triggerAt = json.getLong("triggerAt");
                String category = json.getString("category");
                if (afterBoot && "boost".equals(category)) {
                    prefs.edit().remove(key).apply();
                    continue;
                }
                String savedZone = json.optString("zone");
                TimeZone currentZone = TimeZone.getDefault();
                if (!savedZone.isEmpty() && !savedZone.equals(currentZone.getID())
                        && !"boost".equals(category) && !"wheel".equals(category)) {
                    Calendar previous = Calendar.getInstance(TimeZone.getTimeZone(savedZone));
                    previous.setTimeInMillis(triggerAt);
                    Calendar local = Calendar.getInstance(currentZone);
                    local.clear();
                    local.set(previous.get(Calendar.YEAR), previous.get(Calendar.MONTH),
                            previous.get(Calendar.DAY_OF_MONTH), previous.get(Calendar.HOUR_OF_DAY),
                            previous.get(Calendar.MINUTE));
                    triggerAt = local.getTimeInMillis();
                }
                if (triggerAt <= now) {
                    prefs.edit().remove(key).apply();
                    continue;
                }
                schedule(
                        context,
                        id,
                        json.getString("channel"),
                        json.getString("title"),
                        json.getString("body"),
                        category,
                        triggerAt
                );
            } catch (JSONException error) {
                prefs.edit().remove(key).apply();
            }
        }
    }

    static void showNow(
            Context context,
            int id,
            String channel,
            String title,
            String body,
            String category
    ) {
        if (!canPostNotifications(context)) return;
        ensureChannels(context);
        String token = UUID.randomUUID().toString();
        context.getSharedPreferences(TAP_PREFS, Context.MODE_PRIVATE)
                .edit().putString(String.valueOf(id), token).apply();
        Intent tapIntent = new Intent(context, MainActivity.class)
                .setAction(ACTION_TAP)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra(EXTRA_CATEGORY, category)
                .putExtra(EXTRA_ID, id)
                .putExtra(EXTRA_TAP_TOKEN, token);
        PendingIntent tapPending = PendingIntent.getActivity(
                context,
                id,
                tapIntent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
        );

        Notification.Builder builder = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                ? new Notification.Builder(context, channel)
                : new Notification.Builder(context);
        builder.setSmallIcon(R.drawable.pathwise_monochrome)
                .setContentTitle(title)
                .setContentText(body)
                .setAutoCancel(true)
                .setContentIntent(tapPending);

        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager != null) {
            manager.notify(id, builder.build());
        }
    }

    // Android may recreate the launcher task with its original notification
    // intent. A locally issued token allows each notification to route once.
    static boolean consumeTap(Context context, int id, String token) {
        SharedPreferences taps = context.getSharedPreferences(TAP_PREFS, Context.MODE_PRIVATE);
        String key = String.valueOf(id);
        if (!token.equals(taps.getString(key, null))) return false;
        taps.edit().remove(key).apply();
        return true;
    }

    static boolean consumeScheduled(Context context, int id, long expectedTrigger) {
        SharedPreferences preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        String raw = preferences.getString(String.valueOf(id), null);
        if (raw == null) return false;
        try {
            if (new JSONObject(raw).getLong("triggerAt") != expectedTrigger) return false;
            preferences.edit().remove(String.valueOf(id)).apply();
            // Inexact alarms can arrive late. Avoid presenting a stale reminder.
            if (System.currentTimeMillis() - expectedTrigger > 30 * 60 * 1000L) return false;
            if (id >= 2000) return true;
            Calendar now = Calendar.getInstance();
            int day = now.get(Calendar.YEAR) * 1000 + now.get(Calendar.DAY_OF_YEAR);
            SharedPreferences cadence = context.getSharedPreferences(
                    "pathwise_notification_cadence", Context.MODE_PRIVATE);
            int count = cadence.getInt("day", -1) == day ? cadence.getInt("count", 0) : 0;
            if (count >= 2) return false;
            cadence.edit().putInt("day", day).putInt("count", count + 1).apply();
            return true;
        } catch (JSONException ignored) {
            return false;
        }
    }

    private static PendingIntent alarmIntent(
            Context context,
            int id,
            String channel,
            String title,
            String body,
            String category,
            long triggerAtMillis
    ) {
        Intent intent = new Intent(context, NotificationReceiver.class)
                .putExtra(EXTRA_ID, id)
                .putExtra(EXTRA_TRIGGER_AT, triggerAtMillis)
                .putExtra(EXTRA_CHANNEL, channel)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_BODY, body)
                .putExtra(EXTRA_CATEGORY, category);
        return PendingIntent.getBroadcast(
                context,
                id,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
        );
    }

    private static void saveScheduled(
            Context context,
            int id,
            String channel,
            String title,
            String body,
            String category,
            long triggerAtMillis
    ) {
        try {
            JSONObject json = new JSONObject();
            json.put("id", id);
            json.put("channel", channel);
            json.put("title", title);
            json.put("body", body);
            json.put("category", category);
            json.put("triggerAt", triggerAtMillis);
            json.put("zone", TimeZone.getDefault().getID());
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit()
                    .putString(String.valueOf(id), json.toString())
                    .apply();
        } catch (JSONException ignored) {
        }
    }
}
