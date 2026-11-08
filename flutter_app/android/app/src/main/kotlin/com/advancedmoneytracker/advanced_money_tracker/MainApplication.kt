package com.advancedmoneytracker.advanced_money_tracker

import io.flutter.app.FlutterApplication

class MainApplication : FlutterApplication() {
    companion object {
        init {
            // Mitigates broken IPv6 network routes (e.g. residential ISP IPv6 blackholes)
            // by prioritizing IPv4 stack for all native network sockets, OkHttp, and Firebase.
            try {
                System.setProperty("java.net.preferIPv4Stack", "true")
                System.setProperty("java.net.preferIPv6Addresses", "false")
            } catch (_: Exception) {
                // Ignore if security manager restricts system properties
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        try {
            System.setProperty("java.net.preferIPv4Stack", "true")
            System.setProperty("java.net.preferIPv6Addresses", "false")
        } catch (_: Exception) {}
    }
}
