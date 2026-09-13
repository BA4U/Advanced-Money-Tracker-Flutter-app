package com.advancedmoneytracker.advanced_money_tracker.sms

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Telephony
import android.telephony.SmsMessage
import android.util.Log
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class SmsBroadcastReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "SmsBroadcastReceiver"
        private const val PREFS_NAME = "sms_detection"
        private const val PENDING_SMS_KEY = "pending_background_sms"
        // Written by the Dart `shared_preferences` plugin (legacy backend):
        // file "FlutterSharedPreferences", keys prefixed "flutter.".
        private const val FLUTTER_PREFS_NAME = "FlutterSharedPreferences"
        private const val ENABLED_PREF_KEY = "flutter.sms_detection_enabled"
        var methodChannel: MethodChannel? = null
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return

        // The Settings toggle only ever changed a Dart-side flag and an
        // in-memory `methodChannel` reference — this receiver itself never
        // checked it, so SMS forwarding kept running (or resumed on the next
        // cold start) regardless of whether the user had turned detection
        // off. Read the same persisted flag the Settings screen writes.
        val prefs = context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
        val enabled = prefs.getBoolean(ENABLED_PREF_KEY, false)
        Log.d(TAG, "SMS detection enabled flag: $enabled (key: $ENABLED_PREF_KEY)")
        if (!enabled) {
            Log.d(TAG, "SMS detection disabled — ignoring received SMS")
            return
        }

        val bundle: Bundle? = intent.extras
        val pdus = bundle?.get("pdus") as? Array<*>
        if (pdus == null || pdus.isEmpty()) return

        val messages = mutableListOf<SmsMessage>()
        for (pdu in pdus) {
            val format = bundle.getString("format")
            val message = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                SmsMessage.createFromPdu(pdu as ByteArray, format)
            } else {
                @Suppress("DEPRECATION")
                SmsMessage.createFromPdu(pdu as ByteArray)
            }
            messages.add(message)
        }

        val fullBody = messages.joinToString("") { it.messageBody ?: "" }
        val sender = messages.firstOrNull()?.originatingAddress ?: ""
        val timestamp = messages.firstOrNull()?.timestampMillis ?: System.currentTimeMillis()

        Log.d(TAG, "SMS received from: $sender")

        val smsData = JSONObject().apply {
            put("sender", sender)
            put("body", fullBody)
            put("timestampMillis", timestamp)
        }

        if (methodChannel != null) {
            methodChannel?.invokeMethod("onSmsReceived", mapOf(
                "sender" to sender,
                "body" to fullBody,
                "timestampMillis" to timestamp
            ))
            Log.d(TAG, "SMS forwarded to Flutter via MethodChannel")
        } else {
            storePendingSms(context, smsData.toString())
            Log.d(TAG, "Flutter not available, stored SMS as pending")
        }
    }

    private fun storePendingSms(context: Context, smsJson: String) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val existing = prefs.getString(PENDING_SMS_KEY, "[]") ?: "[]"
        val list = org.json.JSONArray(existing)
        list.put(org.json.JSONObject(smsJson))

        val trimmed = org.json.JSONArray()
        val startIndex = maxOf(0, list.length() - 20)
        for (i in startIndex until list.length()) {
            trimmed.put(list.get(i))
        }

        prefs.edit().putString(PENDING_SMS_KEY, trimmed.toString()).apply()
        Log.d(TAG, "Stored pending SMS (queue size: ${trimmed.length()})")
    }
}
