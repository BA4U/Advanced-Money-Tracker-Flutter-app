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
            // 2026-11-13: Android IGNORES the two java.net properties above
            // (logcat: 'Ignoring attempt to set property
            // "java.net.preferIPv6Addresses"'), so they never helped. The
            // real fix for networks with broken IPv6 is Ipv4FallbackProxy —
            // see that file. Installed here so it is in place before any
            // Firebase network call.
            Ipv4FallbackProxy.install()
        }
    }

    override fun onCreate() {
        super.onCreate()
        Ipv4FallbackProxy.watchNetwork(this)
        try {
            System.setProperty("java.net.preferIPv4Stack", "true")
            System.setProperty("java.net.preferIPv6Addresses", "false")
        } catch (_: Exception) {}
    }
}
