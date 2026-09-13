package com.advancedmoneytracker.advanced_money_tracker.sms

import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.provider.Telephony
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

class SmsReader(private val context: Context) {

    companion object {
        private const val TAG = "SmsReader"
    }

    fun readRecentSms(limit: Int = 50, offset: Int = 0): String {
        val messages = JSONArray()

        try {
            val uri: Uri = Telephony.Sms.Inbox.CONTENT_URI
            val projection = arrayOf(
                Telephony.Sms.Inbox.ADDRESS,
                Telephony.Sms.Inbox.BODY,
                Telephony.Sms.Inbox.DATE
            )
            val sortOrder = "${Telephony.Sms.Inbox.DATE} DESC"

            val cursor: Cursor? = context.contentResolver.query(
                uri,
                projection,
                null,
                null,
                sortOrder
            )

            cursor?.use { c ->
                var count = 0
                var skipped = 0
                while (c.moveToNext()) {
                    if (skipped < offset) {
                        skipped++
                        continue
                    }
                    if (count >= limit) break

                    val addressIndex = c.getColumnIndex(Telephony.Sms.Inbox.ADDRESS)
                    val bodyIndex = c.getColumnIndex(Telephony.Sms.Inbox.BODY)
                    val dateIndex = c.getColumnIndex(Telephony.Sms.Inbox.DATE)

                    val address = if (addressIndex >= 0) c.getString(addressIndex) ?: "" else ""
                    val body = if (bodyIndex >= 0) c.getString(bodyIndex) ?: "" else ""
                    val date = if (dateIndex >= 0) c.getLong(dateIndex) else 0L

                    val msg = JSONObject().apply {
                        put("sender", address)
                        put("body", body)
                        put("timestampMillis", date)
                    }
                    messages.put(msg)
                    count++
                }
            }

            Log.d(TAG, "Read ${messages.length()} SMS from inbox (limit: $limit, offset: $offset)")
        } catch (e: Exception) {
            Log.e(TAG, "Error reading SMS inbox: ${e.message}")
        }

        return messages.toString()
    }
}
