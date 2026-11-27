package com.safecircle.safecircle

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Color
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class LiveSafetyWidgetProvider : HomeWidgetProvider() {

    companion object {
        const val ACTION_LIVE_SOS_TRIGGER = "com.safecircle.ACTION_LIVE_SOS_TRIGGER"
        const val CHANNEL_ID = "live_safety_channel"
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_LIVE_SOS_TRIGGER) {
            // 1. Haptic Feedback
            try {
                val vibrator = context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vibrator?.vibrate(VibrationEffect.createOneShot(500, VibrationEffect.DEFAULT_AMPLITUDE))
                } else {
                    @Suppress("DEPRECATION")
                    vibrator?.vibrate(500)
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }

            // 2. Trigger Dart background callback
            val prefs = HomeWidgetPlugin.getData(context)
            val currentCount = prefs.getInt("sos_tap_count", 0)
            val now = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).format(Date())
            
            prefs.edit()
                .putBoolean("is_sos_triggered", true)
                .putInt("sos_tap_count", currentCount + 1)
                .putString("last_trigger_time", now)
                .putString("live_sos_trigger_payload", "open_details") // Hint for flutter
                .apply()

            val backgroundIntent = Intent(context, es.antonborri.home_widget.HomeWidgetBackgroundReceiver::class.java).apply {
                action = "es.antonborri.home_widget.action.BACKGROUND"
                data = android.net.Uri.parse("safecircle://sos_trigger")
            }
            context.sendBroadcast(backgroundIntent)

            // 3. Show Native Notification
            showNotification(context)

            // 4. Open MainActivity after 2 seconds
            Handler(Looper.getMainLooper()).postDelayed({
                val openAppIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    putExtra("route", "area_details") // Custom payload to parse in main
                }
                try {
                    context.startActivity(openAppIntent)
                } catch (e: Exception) {
                    e.printStackTrace()
                }
            }, 2000)
        }
    }

    private fun showNotification(context: Context) {
        val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Live Safety Widget",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Notifications for Live Safety Widget"
            }
            notificationManager.createNotificationChannel(channel)
        }

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("SOS Alert Triggered")
            .setContentText("Live location shared with your Family Circle.")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .build()

        notificationManager.notify(999, notification)
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val areaName = widgetData.getString("live_area_name", "Locating...")
        val riskStatus = widgetData.getString("live_risk_status", "Safe")

        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.widget_live_safety).apply {
                setTextViewText(R.id.live_area_name, areaName)
                setTextViewText(R.id.live_risk_status, riskStatus)

                if (riskStatus == "High Alert" || riskStatus == "Caution") {
                    setTextColor(R.id.live_risk_status, Color.parseColor("#EF4444")) // Red
                } else {
                    setTextColor(R.id.live_risk_status, Color.parseColor("#A5D6A7")) // Green
                }

                // SOS Button click intent
                val sosIntent = Intent(context, LiveSafetyWidgetProvider::class.java).apply {
                    action = ACTION_LIVE_SOS_TRIGGER
                }
                val pendingIntent = PendingIntent.getBroadcast(
                    context,
                    1,
                    sosIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                setOnClickPendingIntent(R.id.live_sos_button, pendingIntent)

                // Background tap intent
                val openAppIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                }
                val openAppPendingIntent = PendingIntent.getActivity(
                    context,
                    2,
                    openAppIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                setOnClickPendingIntent(R.id.widget_live_safety_container, openAppPendingIntent)
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
