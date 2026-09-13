package com.advancedmoneytracker.advanced_money_tracker.sms

import android.Manifest
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.SystemClock
import android.provider.Telephony
import android.util.Log
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * Daily AlarmManager-based full inbox rescan. Acts as a safety net when
 * WorkManager's SmsCatchUpWorker is killed by aggressive OEM background
 * policies — AlarmManager is a lower-level OS service that OEMs cannot
 * easily disable for individual apps.
 *
 * Scheduled once from MainActivity and re-scheduled inside onReceive
 * so it survives reboots (the initial schedule is lost, but the first
 * fire re-establishes it).
 */
class SmsAlarmReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "SmsAlarmReceiver"
        private const val REQUEST_CODE = 20260726
        private const val ACTION_SCAN = "com.advancedmoneytracker.ACTION_SMS_ALARM_SCAN"
        private const val PREFS_NAME = "sms_detection"
        private const val PENDING_SMS_KEY = "pending_background_sms"
        private const val LAST_SCANNED_KEY = "last_scanned_timestamp"
        private const val FLUTTER_PREFS_NAME = "FlutterSharedPreferences"
        private const val ENABLED_PREF_KEY = "flutter.sms_detection_enabled"
        private const val INTERVAL_MS = 24 * 60 * 60 * 1000L // 24 hours

        /**
         * Schedules (or re-schedules) the daily alarm. Safe to call
         * unconditionally — SET_AND_ALLOW_WHILE_IDLE_AND_SLEEPING means
         * this works on Doze + deep sleep.
         */
        fun schedule(context: Context) {
            val intent = Intent(context, SmsAlarmReceiver::class.java).apply {
                action = ACTION_SCAN
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            alarmManager.setAndAllowWhileIdle(
                AlarmManager.ELAPSED_REALTIME_WAKEUP,
                SystemClock.elapsedRealtime() + INTERVAL_MS,
                pendingIntent
            )
            Log.d(TAG, "Daily alarm scheduled (next fire in 24h)")
        }

        fun cancel(context: Context) {
            val intent = Intent(context, SmsAlarmReceiver::class.java).apply {
                action = ACTION_SCAN
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
            )
            pendingIntent?.cancel()
            Log.d(TAG, "Daily alarm cancelled")
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_SCAN) return

        // Re-schedule for the next day so the alarm survives reboots
        schedule(context)

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val enabled = context
            .getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(ENABLED_PREF_KEY, false)
        if (!enabled) {
            Log.d(TAG, "Detection disabled — skipping daily scan")
            return
        }

        val readGranted = ContextCompat.checkSelfPermission(
            context, Manifest.permission.READ_SMS
        ) == PackageManager.PERMISSION_GRANTED
        if (!readGranted) {
            Log.d(TAG, "READ_SMS not granted — skipping daily scan")
            return
        }

        try {
            val uri = Telephony.Sms.Inbox.CONTENT_URI
            val projection = arrayOf(
                Telephony.Sms.Inbox.ADDRESS,
                Telephony.Sms.Inbox.BODY,
                Telephony.Sms.Inbox.DATE
            )
            val sortOrder = "${Telephony.Sms.Inbox.DATE} DESC"
            val limit = 200

            val newMessages = JSONArray()
            context.contentResolver.query(
                uri, projection, null, null, "$sortOrder LIMIT $limit"
            )?.use { cursor ->
                val addressIdx = cursor.getColumnIndex(Telephony.Sms.Inbox.ADDRESS)
                val bodyIdx = cursor.getColumnIndex(Telephony.Sms.Inbox.BODY)
                val dateIdx = cursor.getColumnIndex(Telephony.Sms.Inbox.DATE)

                while (cursor.moveToNext()) {
                    newMessages.put(JSONObject().apply {
                        put("sender", if (addressIdx >= 0) cursor.getString(addressIdx) ?: "" else "")
                        put("body", if (bodyIdx >= 0) cursor.getString(bodyIdx) ?: "" else "")
                        put("timestampMillis", if (dateIdx >= 0) cursor.getLong(dateIdx) else 0L)
                    })
                }
            }

            if (newMessages.length() > 0) {
                val existing = prefs.getString(PENDING_SMS_KEY, "[]") ?: "[]"
                val combined = JSONArray(existing)
                for (i in 0 until newMessages.length()) combined.put(newMessages.getJSONObject(i))

                val trimmed = JSONArray()
                val startIndex = maxOf(0, combined.length() - 20)
                for (i in startIndex until combined.length()) trimmed.put(combined.get(i))

                prefs.edit()
                    .putString(PENDING_SMS_KEY, trimmed.toString())
                    .apply()
                Log.d(TAG, "Daily scan found ${newMessages.length()} messages (queue: ${trimmed.length()})")
            } else {
                Log.d(TAG, "Daily scan found no new messages")
            }
        } catch (e: Exception) {
            Log.e(TAG, "Daily scan failed: ${e.message}")
        }
    }
}
