package com.advancedmoneytracker.advanced_money_tracker

import android.content.Context
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import com.advancedmoneytracker.advanced_money_tracker.sms.SmsAlarmReceiver
import com.advancedmoneytracker.advanced_money_tracker.sms.SmsPlugin

class MainActivity: FlutterFragmentActivity() {
    private var smsPlugin: SmsPlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        smsPlugin = SmsPlugin(flutterEngine, this, applicationContext)

        // Re-establishes the native catch-up worker if the process/job was
        // previously killed and never rescheduled — cheap no-op otherwise
        // (ExistingPeriodicWorkPolicy.KEEP).
        val enabled = applicationContext
            .getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getBoolean("flutter.sms_detection_enabled", false)
        if (enabled) {
            SmsPlugin.scheduleCatchUpWorker(applicationContext)
            SmsAlarmReceiver.schedule(applicationContext)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        smsPlugin?.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
