package com.advancedmoneytracker.advanced_money_tracker.sms

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.provider.Telephony
import android.util.Log
import androidx.core.content.ContextCompat
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONArray
import org.json.JSONObject

/**
 * Periodic native re-read of the SMS inbox, run by Android's real WorkManager
 * (independent of the Dart `workmanager` package, whose headless FlutterEngine
 * never has [SmsPlugin]'s hand-wired MethodChannel registered — see
 * [SmsPlugin] for why the periodic catch-up has to live here instead).
 *
 * Exists purely as a second producer into the same dead-letter queue
 * [SmsBroadcastReceiver] already writes to (`pending_background_sms`) — all
 * parsing/dedup/Firestore-write logic stays in Dart, replayed on next app
 * open via `SmsDetectionService.drainPendingBackgroundSms()`. This worker is
 * the safety net for SMS that arrive while the app is fully closed and the
 * broadcast receiver's process gets killed before it can forward or even
 * stash the message (e.g. aggressive OEM background-kill policies).
 */
class SmsCatchUpWorker(context: Context, params: WorkerParameters) :
    Worker(context, params) {

    companion object {
        private const val TAG = "SmsCatchUpWorker"
        const val UNIQUE_WORK_NAME = "sms_catch_up"
        private const val PREFS_NAME = "sms_detection"
        private const val PENDING_SMS_KEY = "pending_background_sms"
        private const val LAST_SCANNED_KEY = "last_scanned_timestamp"
        private const val FLUTTER_PREFS_NAME = "FlutterSharedPreferences"
        private const val ENABLED_PREF_KEY = "flutter.sms_detection_enabled"
    }

    override fun doWork(): Result {
        val context = applicationContext
        val enabled = context
            .getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(ENABLED_PREF_KEY, false)
        if (!enabled) {
            Log.d(TAG, "SMS detection disabled — skipping catch-up scan")
            return Result.success()
        }

        val readGranted = ContextCompat.checkSelfPermission(
            context, Manifest.permission.READ_SMS
        ) == PackageManager.PERMISSION_GRANTED
        if (!readGranted) {
            Log.d(TAG, "READ_SMS not granted — skipping catch-up scan")
            return Result.success()
        }

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val since = prefs.getLong(LAST_SCANNED_KEY, System.currentTimeMillis())
        var newest = since

        try {
            val uri = Telephony.Sms.Inbox.CONTENT_URI
            val projection = arrayOf(
                Telephony.Sms.Inbox.ADDRESS,
                Telephony.Sms.Inbox.BODY,
                Telephony.Sms.Inbox.DATE
            )
            val selection = "${Telephony.Sms.Inbox.DATE} > ?"
            val selectionArgs = arrayOf(since.toString())
            val sortOrder = "${Telephony.Sms.Inbox.DATE} ASC"

            val newMessages = JSONArray()
            context.contentResolver.query(
                uri, projection, selection, selectionArgs, sortOrder
            )?.use { cursor ->
                val addressIdx = cursor.getColumnIndex(Telephony.Sms.Inbox.ADDRESS)
                val bodyIdx = cursor.getColumnIndex(Telephony.Sms.Inbox.BODY)
                val dateIdx = cursor.getColumnIndex(Telephony.Sms.Inbox.DATE)

                while (cursor.moveToNext()) {
                    val date = if (dateIdx >= 0) cursor.getLong(dateIdx) else 0L
                    newMessages.put(JSONObject().apply {
                        put("sender", if (addressIdx >= 0) cursor.getString(addressIdx) ?: "" else "")
                        put("body", if (bodyIdx >= 0) cursor.getString(bodyIdx) ?: "" else "")
                        put("timestampMillis", date)
                    })
                    if (date > newest) newest = date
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
                    .putLong(LAST_SCANNED_KEY, newest)
                    .apply()
                Log.d(TAG, "Catch-up found ${newMessages.length()} new SMS (queue size: ${trimmed.length()})")
            } else {
                prefs.edit().putLong(LAST_SCANNED_KEY, newest).apply()
            }

            return Result.success()
        } catch (e: Exception) {
            Log.e(TAG, "Catch-up scan failed: ${e.message}")
            return Result.retry()
        }
    }
}
