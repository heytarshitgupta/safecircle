package com.safecircle.safecircle

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.text.TextUtils
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import android.telephony.SmsManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.safecircle.safecircle/sos"

    private fun formatForWhatsApp(raw: String): String {
        val digits = raw.replace("[^0-9]".toRegex(), "")
        return when {
            digits.length == 10 -> "91$digits"
            digits.length == 11 && digits.startsWith("0") -> "91" + digits.substring(1)
            else -> digits
        }
    }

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
                "directCall" -> {
                    val phone = call.argument<String>("phoneNumber")
                    if (phone.isNullOrBlank()) {
                        result.error("INVALID_NUMBER", "Phone number is empty", null)
                    } else {
                        val cleanNumber = phone.replace("[^0-9+]".toRegex(), "")
                        val callUri = Uri.parse("tel:$cleanNumber")
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED) {
                            try {
                                val callIntent = Intent(Intent.ACTION_CALL, callUri).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(callIntent)
                                result.success(true)
                            } catch (e: Exception) {
                                val dialIntent = Intent(Intent.ACTION_DIAL, callUri).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(dialIntent)
                                result.success(false)
                            }
                        } else {
                            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.CALL_PHONE), 101)
                            val dialIntent = Intent(Intent.ACTION_DIAL, callUri).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(dialIntent)
                            result.success(false)
                        }
                    }
                }
                "sendDirectSms" -> {
                    val phone = call.argument<String>("phoneNumber")
                    val message = call.argument<String>("message")
                    if (phone.isNullOrBlank() || message.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Phone or message is empty", null)
                    } else {
                        val cleanNumber = phone.replace("[^0-9+]".toRegex(), "")
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED) {
                            try {
                                val smsManager: SmsManager = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                    this.getSystemService(SmsManager::class.java)
                                } else {
                                    @Suppress("DEPRECATION")
                                    SmsManager.getDefault()
                                }
                                val parts = smsManager.divideMessage(message)
                                smsManager.sendMultipartTextMessage(cleanNumber, null, parts, null, null)
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("SMS_FAILED", e.message, null)
                            }
                        } else {
                            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.SEND_SMS), 102)
                            result.error("PERMISSION_DENIED", "SEND_SMS permission not granted", null)
                        }
                    }
                }
                "isAccessibilityEnabled" -> {
                    result.success(isAccessibilityEnabled())
                }
                "openAccessibilitySettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "requestIgnoreBatteryOptimizations" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val powerManager = getSystemService(android.os.PowerManager::class.java)
                            if (!powerManager.isIgnoringBatteryOptimizations(packageName)) {
                                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                    data = Uri.parse("package:$packageName")
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } else {
                                result.success(true)
                            }
                        } else {
                            result.success(true)
                        }
                    } catch (e: Exception) {
                        try {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e2: Exception) {
                            result.error("ERROR", e2.message, null)
                        }
                    }
                }
                "openAppDetailsSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                            data = Uri.parse("package:$packageName")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "shareWhatsApp" -> {
                    val phone = call.argument<String>("phoneNumber")
                    val phoneList = call.argument<List<String>>("phoneNumbers")
                    val message = call.argument<String>("message")
                    if (message.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Message is empty", null)
                    } else {
                        val cleanNumbers = mutableListOf<String>()
                        if (phoneList != null && phoneList.isNotEmpty()) {
                            for (p in phoneList) {
                                val formatted = formatForWhatsApp(p)
                                if (formatted.isNotEmpty()) cleanNumbers.add(formatted)
                            }
                        } else if (!phone.isNullOrBlank()) {
                            val formatted = formatForWhatsApp(phone)
                            if (formatted.isNotEmpty()) cleanNumbers.add(formatted)
                        }

                        val firstTarget = if (cleanNumbers.isNotEmpty()) cleanNumbers[0] else ""
                        val remainingTargets = if (cleanNumbers.size > 1) cleanNumbers.subList(1, cleanNumbers.size) else emptyList()

                        // Activate auto-send in accessibility service
                        WhatsAppAccessibilityService.startAutoSend(message, remainingTargets)

                        var launched = false
                        try {
                            val intent = if (firstTarget.isNotEmpty()) {
                                val uri = Uri.parse("whatsapp://send?phone=$firstTarget&text=" + Uri.encode(message))
                                Intent(Intent.ACTION_VIEW, uri).apply {
                                    setPackage("com.whatsapp")
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                            } else {
                                Intent(Intent.ACTION_SEND).apply {
                                    type = "text/plain"
                                    putExtra(Intent.EXTRA_TEXT, message)
                                    setPackage("com.whatsapp")
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                            }
                            startActivity(intent)
                            launched = true
                        } catch (e: Exception) {
                            try {
                                val intentW4b = if (firstTarget.isNotEmpty()) {
                                    val uriW4b = Uri.parse("whatsapp://send?phone=$firstTarget&text=" + Uri.encode(message))
                                    Intent(Intent.ACTION_VIEW, uriW4b).apply {
                                        setPackage("com.whatsapp.w4b")
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                } else {
                                    Intent(Intent.ACTION_SEND).apply {
                                        type = "text/plain"
                                        putExtra(Intent.EXTRA_TEXT, message)
                                        setPackage("com.whatsapp.w4b")
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                }
                                startActivity(intentW4b)
                                launched = true
                            } catch (e2: Exception) {
                                try {
                                    val webUri = if (firstTarget.isNotEmpty()) {
                                        Uri.parse("https://wa.me/$firstTarget?text=" + Uri.encode(message))
                                    } else {
                                        Uri.parse("https://api.whatsapp.com/send?text=" + Uri.encode(message))
                                    }
                                    val webIntent = Intent(Intent.ACTION_VIEW, webUri).apply {
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(webIntent)
                                    launched = true
                                } catch (e3: Exception) {
                                    result.error("WHATSAPP_FAILED", e3.message, null)
                                }
                            }
                        }
                        if (launched) {
                            result.success(true)
                        }
                    }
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

    private fun isAccessibilityEnabled(): Boolean {
        try {
            // 1. Check via system AccessibilityManager for live enabled services
            val am = getSystemService(android.content.Context.ACCESSIBILITY_SERVICE) as? android.view.accessibility.AccessibilityManager
            if (am != null) {
                val runningServices = am.getEnabledAccessibilityServiceList(android.accessibilityservice.AccessibilityServiceInfo.FEEDBACK_ALL_MASK)
                for (service in runningServices) {
                    val id = service.id?.lowercase() ?: ""
                    if (id.contains(packageName.lowercase()) && id.contains("whatsappaccessibilityservice")) {
                        return true
                    }
                }
            }

            // 2. Check via Settings.Secure ENABLED_ACCESSIBILITY_SERVICES (handles both full and short component names)
            val enabledServices = Settings.Secure.getString(
                contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
            ) ?: return false
            val colonSplitter = TextUtils.SimpleStringSplitter(':')
            colonSplitter.setString(enabledServices)
            val pkg = packageName.lowercase()
            while (colonSplitter.hasNext()) {
                val componentStr = colonSplitter.next().lowercase()
                if (componentStr.contains(pkg) && componentStr.contains("whatsappaccessibilityservice")) {
                    return true
                }
            }
        } catch (_: Exception) {}
        return false
    }
}
