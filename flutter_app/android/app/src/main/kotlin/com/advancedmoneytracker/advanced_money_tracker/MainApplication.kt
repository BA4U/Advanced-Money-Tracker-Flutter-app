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
            // "java.net.preferIPv6Addresses"'), so they never helped. On a
            // network that hands out IPv6 addresses but cannot route them,
            // Firestore's gRPC channel tries the IPv6 address first and sits
            // there: "Could not reach Cloud Firestore backend" on every cold
            // start, with the app running from cache. gRPC's newer pick-first
            // balancer races IPv4 against IPv6 (Happy Eyeballs) instead. It is
            // switched on by environment variables that gRPC reads once, when
            // its classes first load — so they must be set here, before any
            // Firebase call. Harmless on healthy networks.
            try {
                android.system.Os.setenv("GRPC_EXPERIMENTAL_ENABLE_NEW_PICK_FIRST", "true", true)
                // The Happy Eyeballs switch was renamed between gRPC versions
                // (1.62 bundled today reads the first, 1.69+ the second), so
                // set both and a Firebase upgrade cannot silently undo this.
                android.system.Os.setenv("GRPC_EXPERIMENTAL_XDS_DUALSTACK_ENDPOINTS", "true", true)
                android.system.Os.setenv("GRPC_PF_USE_HAPPY_EYEBALLS", "true", true)
            } catch (_: Throwable) {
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
