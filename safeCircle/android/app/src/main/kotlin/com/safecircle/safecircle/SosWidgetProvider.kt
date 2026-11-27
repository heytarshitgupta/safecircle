package com.safecircle.safecircle

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

class SosWidgetProvider : HomeWidgetProvider() {

    companion object {
        const val ACTION_TRIGGER_SOS = "com.safecircle.ACTION_TRIGGER_SOS"
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_TRIGGER_SOS) {
            // 1. Instant haptic confirmation so user feels tactile feedback silently
            try {
                val vibrator = context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vibrator?.vibrate(VibrationEffect.createOneShot(400, VibrationEffect.DEFAULT_AMPLITUDE))
                } else {
                    @Suppress("DEPRECATION")
                    vibrator?.vibrate(400)
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }

            // 2. Directly write state to HomeWidget shared storage (no slow Dart isolate needed)
            val prefs = HomeWidgetPlugin.getData(context)
            val currentCount = prefs.getInt("sos_tap_count", 0)
            val now = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).format(Date())
            val nowMs = System.currentTimeMillis()
            val lastTapMs = prefs.getLong("last_tap_timestamp_ms", 0L)
            var rapidCount = prefs.getInt("sos_rapid_tap_count", 0)

            // 3-second rapid tap evaluation window
            if (nowMs - lastTapMs <= 3000) {
                rapidCount += 1
            } else {
                rapidCount = 1
            }

            prefs.edit()
                .putBoolean("is_sos_triggered", true)
                .putInt("sos_tap_count", currentCount + 1)
                .putString("last_trigger_time", now)
                .putLong("last_tap_timestamp_ms", nowMs)
                .putInt("sos_rapid_tap_count", rapidCount)
                .putString("live_sos_trigger_payload", "open_details") // Hint for flutter to auto-open
                .apply()

            // 3. Wake up Dart background isolate to perform Supabase insert
            val backgroundIntent = Intent(context, es.antonborri.home_widget.HomeWidgetBackgroundReceiver::class.java).apply {
                action = "es.antonborri.home_widget.action.BACKGROUND"
                data = android.net.Uri.parse("safecircle://sos_trigger")
            }
            context.sendBroadcast(backgroundIntent)

            // 4. Show Native Notification
            val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel("live_safety_channel", "Live Safety Widget", NotificationManager.IMPORTANCE_HIGH)
                notificationManager.createNotificationChannel(channel)
            }
            val notification = NotificationCompat.Builder(context, "live_safety_channel")
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle("SOS Alert Triggered")
                .setContentText("Live location shared with your Family Circle.")
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .build()
            notificationManager.notify(999, notification)

            // 5. Open MainActivity after 2 seconds
            Handler(Looper.getMainLooper()).postDelayed({
                val openAppIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    putExtra("route", "area_details")
                }
                try {
                    context.startActivity(openAppIntent)
                } catch (e: Exception) {
                    e.printStackTrace()
                }
            }, 2000)
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val decoyType = widgetData.getString("decoy_widget_type", "clock")
        val layoutId = if (decoyType == "weather") R.layout.widget_weather_layout else R.layout.widget_clock_layout

        // Determine sun vs moon icon based on current hour or service override
        val overrideIcon = widgetData.getString("decoy_weather_icon", null)
        val iconRes = if (overrideIcon == "moon") {
            R.drawable.ic_moon_star
        } else if (overrideIcon == "sun") {
            R.drawable.ic_sun
        } else {
            val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
            if (hour in 6..17) R.drawable.ic_sun else R.drawable.ic_moon_star
        }

        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, layoutId).apply {
                setImageViewResource(R.id.stealth_trigger_icon, iconRes)

                // Attach the broadcast click intent to BOTH icons
                val sosPendingIntent = getPendingIntent(context)
                setOnClickPendingIntent(R.id.stealth_trigger_icon, sosPendingIntent)
                try {
                    setOnClickPendingIntent(R.id.live_sos_button, sosPendingIntent)
                } catch (e: Exception) {
                    // Ignored if this is the weather widget without the button
                }

                // Standard click on main clock/text area opens app normally WITHOUT triggering SOS
                val openAppIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                }
                val openAppPendingIntent = PendingIntent.getActivity(
                    context,
                    1,
                    openAppIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                setOnClickPendingIntent(R.id.widget_container, openAppPendingIntent)
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun getPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, SosWidgetProvider::class.java).apply {
            action = ACTION_TRIGGER_SOS
        }
        return PendingIntent.getBroadcast(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
