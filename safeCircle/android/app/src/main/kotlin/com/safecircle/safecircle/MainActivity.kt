package com.safecircle.safecircle

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.core.app.NotificationCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.safecircle.safecircle/sos"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "showLockscreenGuard" -> {
                    showLockscreenGuard()
                    result.success(null)
                }
                "hideLockscreenGuard" -> {
                    hideLockscreenGuard()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun showLockscreenGuard() {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "safecircle_lockscreen_guard",
                "SafeCircle Lock Screen Guard",
                NotificationManager.IMPORTANCE_MAX
            ).apply {
                description = "Persistent lock-screen SOS emergency guard"
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            }
            manager?.createNotificationChannel(channel)
        }

        // Action intent pointing to SosWidgetProvider
        val triggerIntent = Intent(context, SosWidgetProvider::class.java).apply {
            action = SosWidgetProvider.ACTION_TRIGGER_SOS
        }
        val triggerPendingIntent = PendingIntent.getBroadcast(
            context,
            1001,
            triggerIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = NotificationCompat.Builder(context, "safecircle_lockscreen_guard")
            .setSmallIcon(R.mipmap.ic_launcher) // or whatever your small icon is
            .setContentTitle("\ud83d\udee1\ufe0f SafeCircle SOS Guard")
            .setContentText("\ud83d\udc47 Tap the button below \u2014 do NOT tap this card")
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .addAction(0, "\ud83d\udea8 TAP HERE \u2192 TRIGGER SOS", triggerPendingIntent)

        manager?.notify(888, builder.build())
    }

    private fun hideLockscreenGuard() {
        val manager = getSystemService(NotificationManager::class.java)
        manager?.cancel(888)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            val evidenceChannel = NotificationChannel(
                "sos_evidence_channel",
                "SafeCircle Evidence Recording",
                NotificationManager.IMPORTANCE_HIGH
            )
            val auditChannel = NotificationChannel(
                "safety_audit_channel",
                "Safety Audit Monitor",
                NotificationManager.IMPORTANCE_HIGH
            )
            manager?.createNotificationChannel(evidenceChannel)
            manager?.createNotificationChannel(auditChannel)
        }
    }
}
