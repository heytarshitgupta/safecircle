package com.safecircle.safecircle

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityServiceInfo
import android.accessibilityservice.GestureDescription
import android.content.Intent
import android.graphics.Path
import android.graphics.Rect
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import java.util.concurrent.ConcurrentLinkedQueue

class WhatsAppAccessibilityService : AccessibilityService() {

    companion object {
        private const val TAG = "WhatsAppAutoSend"

        @Volatile
        var isServiceConnected = false

        @Volatile
        var isAutoSendActive = false
        var autoSendTimestamp: Long = 0
        var currentSosMessage: String = ""
        val targetPhoneQueue = ConcurrentLinkedQueue<String>()

        fun startAutoSend(message: String, phoneNumbers: List<String>) {
            targetPhoneQueue.clear()
            targetPhoneQueue.addAll(phoneNumbers)
            currentSosMessage = message
            isAutoSendActive = true
            autoSendTimestamp = System.currentTimeMillis()
            Log.d(TAG, "startAutoSend initialized for ${phoneNumbers.size} targets")
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var isPolling = false

    override fun onServiceConnected() {
        super.onServiceConnected()
        isServiceConnected = true
        try {
            val info = serviceInfo ?: AccessibilityServiceInfo()
            info.flags = info.flags or
                    AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS or
                    AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS or
                    AccessibilityServiceInfo.FLAG_INCLUDE_NOT_IMPORTANT_VIEWS
            info.packageNames = arrayOf("com.whatsapp", "com.whatsapp.w4b")
            info.notificationTimeout = 50
            serviceInfo = info
            Log.d(TAG, "SafeCircle WhatsApp Accessibility Service successfully connected!")
        } catch (e: Exception) {
            Log.e(TAG, "Error in onServiceConnected: ${e.message}")
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        isServiceConnected = false
        isAutoSendActive = false
        targetPhoneQueue.clear()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (!isAutoSendActive || event == null) return

        // Safety timeout: 35 seconds
        if (System.currentTimeMillis() - autoSendTimestamp > 35000) {
            isAutoSendActive = false
            targetPhoneQueue.clear()
            return
        }

        val pkgName = event.packageName?.toString() ?: ""
        if (pkgName != "com.whatsapp" && pkgName != "com.whatsapp.w4b") return

        // Attempt send click
        if (!tryClickSendButton(pkgName)) {
            startPolling(pkgName)
        }
    }

    private fun startPolling(pkgName: String) {
        if (isPolling) return
        isPolling = true
        var attempts = 0
        val maxAttempts = 20

        val checkRunnable = object : Runnable {
            override fun run() {
                if (!isAutoSendActive) {
                    isPolling = false
                    return
                }

                val clicked = tryClickSendButton(pkgName)
                if (clicked) {
                    isPolling = false
                } else if (++attempts < maxAttempts) {
                    mainHandler.postDelayed(this, 150)
                } else {
                    isPolling = false
                }
            }
        }
        mainHandler.postDelayed(checkRunnable, 150)
    }

    private fun tryClickSendButton(pkgName: String): Boolean {
        val rootNode = rootInActiveWindow ?: return false

        try {
            val sendButton = findActualSendButton(rootNode, pkgName)
            if (sendButton != null) {
                Log.d(TAG, "Found target WhatsApp Send Button! Executing click...")
                var clickSuccess = sendButton.performAction(AccessibilityNodeInfo.ACTION_CLICK)

                // If performAction didn't succeed, try gesture tap at center of view
                if (!clickSuccess && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    val rect = Rect()
                    sendButton.getBoundsInScreen(rect)
                    if (!rect.isEmpty && rect.width() > 0 && rect.height() > 0) {
                        val path = Path().apply {
                            moveTo(rect.centerX().toFloat(), rect.centerY().toFloat())
                        }
                        val gesture = GestureDescription.Builder()
                            .addStroke(GestureDescription.StrokeDescription(path, 0, 50))
                            .build()
                        clickSuccess = dispatchGesture(gesture, null, null)
                        Log.d(TAG, "Dispatched physical tap gesture at (${rect.centerX()}, ${rect.centerY()}): $clickSuccess")
                    }
                }

                // If still not clicked, try clicking parent
                if (!clickSuccess) {
                    var parent = sendButton.parent
                    while (parent != null && !clickSuccess) {
                        if (parent.isClickable) {
                            clickSuccess = parent.performAction(AccessibilityNodeInfo.ACTION_CLICK)
                        }
                        parent = parent.parent
                    }
                }

                if (clickSuccess) {
                    Log.d(TAG, "WhatsApp Send Button clicked successfully!")

                    // Process next circle member from queue if available
                    val nextPhone = targetPhoneQueue.poll()
                    if (nextPhone != null && nextPhone.isNotBlank()) {
                        mainHandler.postDelayed({
                            try {
                                val digits = nextPhone.replace("[^0-9]".toRegex(), "")
                                val formatted = when {
                                    digits.length == 10 -> "91$digits"
                                    digits.length == 11 && digits.startsWith("0") -> "91" + digits.substring(1)
                                    else -> digits
                                }
                                val uri = Uri.parse("whatsapp://send?phone=$formatted&text=" + Uri.encode(currentSosMessage))
                                val nextIntent = Intent(Intent.ACTION_VIEW, uri).apply {
                                    setPackage(pkgName)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(nextIntent)
                            } catch (e: Exception) {
                                Log.e(TAG, "Error launching next target: ${e.message}")
                            }
                        }, 800)
                    } else {
                        // All members done! Finish auto-send & return back to SafeCircle
                        isAutoSendActive = false
                        targetPhoneQueue.clear()
                        mainHandler.postDelayed({
                            performGlobalAction(GLOBAL_ACTION_BACK)
                        }, 800)
                    }
                    return true
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error in tryClickSendButton: ${e.message}")
        }
        return false
    }

    /**
     * Accurately finds the real send button in WhatsApp, filtering out layout containers like `send_container`.
     */
    private fun findActualSendButton(rootNode: AccessibilityNodeInfo, pkgName: String): AccessibilityNodeInfo? {
        // 1. Direct view ID lookup for the exact button
        val idTargets = arrayOf(
            "$pkgName:id/send",
            "com.whatsapp:id/send",
            "com.whatsapp.w4b:id/send"
        )
        for (targetId in idTargets) {
            val list = rootNode.findAccessibilityNodeInfosByViewId(targetId)
            for (node in list) {
                if (isClickableSendButton(node)) {
                    return node
                }
            }
        }

        // 2. Search by content description ("Send", "संदेश भेजें", "भेजें")
        val descTargets = arrayOf("send", "संदेश भेजें", "भेजें", "send message")
        for (desc in descTargets) {
            val list = rootNode.findAccessibilityNodeInfosByText(desc)
            for (node in list) {
                if (isClickableSendButton(node)) {
                    return node
                }
            }
        }

        // 3. Recursive search looking strictly for leaf clickable buttons
        return findSendButtonRecursively(rootNode)
    }

    private fun isClickableSendButton(node: AccessibilityNodeInfo): Boolean {
        val resId = node.viewIdResourceName?.lowercase() ?: ""
        // Reject container views like send_container, send_layout, etc.
        if (resId.endsWith("send_container") || resId.endsWith("send_layout") || resId.endsWith("footer")) {
            return false
        }
        val className = node.className?.toString() ?: ""
        val isButtonType = className.contains("Button") || className.contains("ImageView") || node.isClickable
        return isButtonType
    }

    private fun findSendButtonRecursively(node: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
        if (node == null) return null

        val resId = node.viewIdResourceName?.lowercase() ?: ""
        val desc = node.contentDescription?.toString()?.lowercase() ?: ""
        val text = node.text?.toString()?.lowercase() ?: ""

        // Strictly check for :id/send (not container)
        val isExactSendId = resId.endsWith(":id/send") && !resId.contains("container") && !resId.contains("layout")
        val isSendDesc = desc == "send" || desc == "send message" || desc == "संदेश भेजें" || desc == "भेजें"
        val isSendText = text == "send" || text == "send message" || text == "संदेश भेजें" || text == "भेजें"

        if (isExactSendId || isSendDesc || isSendText) {
            if (isClickableSendButton(node)) {
                return node
            }
        }

        // Search children
        for (i in 0 until node.childCount) {
            val child = node.getChild(i)
            val found = findSendButtonRecursively(child)
            if (found != null) return found
        }
        return null
    }

    override fun onInterrupt() {
        isAutoSendActive = false
        targetPhoneQueue.clear()
        isPolling = false
    }
}
