package com.advancedmoneytracker.advanced_money_tracker.sms

import android.annotation.SuppressLint
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

@SuppressLint("OverrideAbstract")
class SmsNotificationListener : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        super.onNotificationPosted(sbn)

        val packageName = sbn.packageName.lowercase()
        val isSmsOrBanking = PACKAGE_PATTERNS.any { pattern ->
            packageName.contains(pattern)
        }

        if (!isSmsOrBanking) return

        val extras = sbn.notification.extras
        val title = extras.getString(EXTRA_TITLE) ?: ""
        val text = extras.getString(EXTRA_TEXT) ?: ""

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
            val messages = extras.getCharSequenceArray(EXTRA_MESSAGES)
            if (messages != null && messages.isNotEmpty()) {
                val fullText = messages.joinToString(" ") { it?.toString() ?: "" }
                forwardNotification(packageName, title, fullText, sbn.postTime)
                return
            }
        }

        val body = if (text.isNotBlank()) text else title
        if (body.isNotBlank()) {
            forwardNotification(packageName, title, body, sbn.postTime)
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        // No action needed
    }

    private fun forwardNotification(
        packageName: String,
        title: String,
        body: String,
        timestamp: Long
    ) {
        if (methodChannel == null) return

        Log.d(TAG, "Notification from $packageName: $title")

        methodChannel?.invokeMethod("onSmsReceived", mapOf(
            "sender" to packageName,
            "body" to "[$title] $body",
            "timestampMillis" to timestamp
        ))
    }

    companion object {
        private const val TAG = "SmsNotificationListener"
        var methodChannel: MethodChannel? = null

        private const val EXTRA_TITLE = "android.title"
        private const val EXTRA_TEXT = "android.text"
        private const val EXTRA_MESSAGES = "android.messages"

        private val PACKAGE_PATTERNS = listOf(
            "sms",
            "messaging",
            "messages",
            "hdfc",
            "icici",
            "sbi",
            "axis",
            "kotak",
            "yesbank",
            "pnb",
            "bob",
            "canara",
            "union",
            "idfc",
            "indusind",
            "paytm",
            "phonepe",
            "google pay",
            "gpay",
            "amazon pay",
            "freecharge",
            "mobikwik",
            "cred",
            "bank",
            "visa",
            "mastercard",
            "amex",
            "chase",
            "wells fargo",
            "bank of america",
            "barclays",
            "hsbc",
            "monzo",
            "starling",
            "natwest",
            "revolut",
            "wise",
            "paypal",
            "venmo",
            "cash app",
        )
    }
}
