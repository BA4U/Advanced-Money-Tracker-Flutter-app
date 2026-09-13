package com.advancedmoneytracker.advanced_money_tracker.sms

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import java.util.concurrent.TimeUnit

class SmsPlugin(
    private val flutterEngine: FlutterEngine,
    private val activity: Activity,
    private val context: Context
) {
    companion object {
        private const val CHANNEL = "com.advancedmoneytracker/sms"
        private const val SMS_PERMISSION_REQUEST_CODE = 1001
        private const val TAG = "SmsPlugin"

        /**
         * Re-verifies/enqueues the native periodic catch-up worker. Safe to
         * call unconditionally on every app start (e.g. from
         * `MainActivity.configureFlutterEngine`) — `KEEP` means this is a
         * no-op if already scheduled, and it re-establishes the job if the
         * process/job was previously killed and never rescheduled.
         */
        fun scheduleCatchUpWorker(context: Context) {
            val request = PeriodicWorkRequestBuilder<SmsCatchUpWorker>(15, TimeUnit.MINUTES)
                .build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                SmsCatchUpWorker.UNIQUE_WORK_NAME,
                ExistingPeriodicWorkPolicy.KEEP,
                request
            )
        }
    }

    private val channel: MethodChannel

    init {
        channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        )
        SmsBroadcastReceiver.methodChannel = channel

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermission" -> handleRequestPermission(result)
                "checkPermission" -> handleCheckPermission(result)
                "readInbox" -> handleReadInbox(call.arguments, result)
                "startListening" -> handleStartListening(result)
                "stopListening" -> handleStopListening(result)
                "requestNotificationAccess" -> handleRequestNotificationAccess(result)
                "getPendingBackgroundSms" -> handleGetPendingBackgroundSms(result)
                "checkBatteryOptimizationExempt" -> handleCheckBatteryOptimizationExempt(result)
                "requestBatteryOptimizationExemption" -> handleRequestBatteryOptimizationExemption(result)
                "checkNotificationListenerEnabled" -> handleCheckNotificationListenerEnabled(result)
                else -> result.notImplemented()
            }
        }

        Log.d(TAG, "SmsPlugin initialized")
    }

    private fun handleRequestPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(
                    Manifest.permission.READ_SMS,
                    Manifest.permission.RECEIVE_SMS
                ),
                SMS_PERMISSION_REQUEST_CODE
            )
        }
        result.success(true)
    }

    private fun handleCheckPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val readGranted = ContextCompat.checkSelfPermission(
                context, Manifest.permission.READ_SMS
            ) == PackageManager.PERMISSION_GRANTED
            val receiveGranted = ContextCompat.checkSelfPermission(
                context, Manifest.permission.RECEIVE_SMS
            ) == PackageManager.PERMISSION_GRANTED
            result.success(readGranted || receiveGranted)
        } else {
            result.success(true)
        }
    }

    private fun handleReadInbox(args: Any?, result: MethodChannel.Result) {
        val limit = if (args is Map<*, *>) {
            (args["limit"] as? Int) ?: 50
        } else {
            50
        }
        val offset = if (args is Map<*, *>) {
            (args["offset"] as? Int) ?: 0
        } else {
            0
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val readGranted = ContextCompat.checkSelfPermission(
                context, Manifest.permission.READ_SMS
            ) == PackageManager.PERMISSION_GRANTED
            if (!readGranted) {
                // Distinct error code so the Dart side can tell "permission
                // denied" apart from "genuinely zero matching messages" —
                // both used to look identical (an empty list) to the user.
                result.error("PERMISSION_DENIED", "READ_SMS not granted", null)
                return
            }
        }

        val reader = SmsReader(context)
        val jsonStr = reader.readRecentSms(limit, offset)
        val jsonArray = JSONArray(jsonStr)

        val list = mutableListOf<Map<String, Any>>()
        for (i in 0 until jsonArray.length()) {
            val obj = jsonArray.getJSONObject(i)
            list.add(mapOf(
                "sender" to (obj.optString("sender") ?: ""),
                "body" to (obj.optString("body") ?: ""),
                "timestampMillis" to obj.optLong("timestampMillis", 0L)
            ))
        }
        result.success(list)
    }

    private fun handleStartListening(result: MethodChannel.Result) {
        SmsBroadcastReceiver.methodChannel = channel
        scheduleCatchUpWorker(context)
        SmsAlarmReceiver.schedule(context)
        Log.d(TAG, "SMS listening enabled")
        result.success(true)
    }

    private fun handleStopListening(result: MethodChannel.Result) {
        SmsBroadcastReceiver.methodChannel = null
        WorkManager.getInstance(context).cancelUniqueWork(SmsCatchUpWorker.UNIQUE_WORK_NAME)
        SmsAlarmReceiver.cancel(context)
        Log.d(TAG, "SMS listening disabled")
        result.success(true)
    }

    private fun handleRequestNotificationAccess(result: MethodChannel.Result) {
        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
        activity.startActivity(intent)
        result.success(true)
    }

    private fun handleCheckNotificationListenerEnabled(result: MethodChannel.Result) {
        val enabled = isNotificationListenerEnabled(context)
        result.success(enabled)
    }

    private fun isNotificationListenerEnabled(context: Context): Boolean {
        // Settings.Secure.ENABLED_NOTIFICATION_LISTENERS is @hide — not in the
        // public SDK, so referencing the constant doesn't compile. The
        // underlying setting key is stable and this literal is the standard
        // way to read it.
        val flat = Settings.Secure.getString(
            context.contentResolver,
            "enabled_notification_listeners"
        ) ?: ""
        // Matches this exact service rather than just the package name, so an
        // unrelated listener from the same app can't report a false positive.
        val component = ComponentName(context, SmsNotificationListener::class.java)
        return flat.split(':').any {
            ComponentName.unflattenFromString(it) == component
        }
    }

    private fun handleGetPendingBackgroundSms(result: MethodChannel.Result) {
        val prefs = context.getSharedPreferences("sms_detection", Context.MODE_PRIVATE)
        val pendingStr = prefs.getString("pending_background_sms", "[]") ?: "[]"

        val jsonArray = JSONArray(pendingStr)
        val map = mutableMapOf<String, Map<String, Any>>()

        for (i in 0 until jsonArray.length()) {
            val obj = jsonArray.getJSONObject(i)
            val key = "sms_$i"
            map[key] = mapOf(
                "sender" to (obj.optString("sender") ?: ""),
                "body" to (obj.optString("body") ?: ""),
                "timestampMillis" to obj.optLong("timestampMillis", 0L)
            )
        }

        prefs.edit().remove("pending_background_sms").apply()
        Log.d(TAG, "Retrieved ${map.size} pending background SMS")
        result.success(map)
    }

    private fun handleCheckBatteryOptimizationExempt(result: MethodChannel.Result) {
        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        result.success(pm.isIgnoringBatteryOptimizations(context.packageName))
    }

    private fun handleRequestBatteryOptimizationExemption(result: MethodChannel.Result) {
        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        if (!pm.isIgnoringBatteryOptimizations(context.packageName)) {
            val intent = Intent(
                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                Uri.parse("package:${context.packageName}")
            )
            activity.startActivity(intent)
        }
        result.success(true)
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == SMS_PERMISSION_REQUEST_CODE) {
            val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
            Log.d(TAG, "SMS permission result: $granted")
        }
    }
}
