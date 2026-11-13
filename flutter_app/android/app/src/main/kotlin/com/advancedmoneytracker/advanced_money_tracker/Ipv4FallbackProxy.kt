package com.advancedmoneytracker.advanced_money_tracker

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.ProxySelector
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketAddress
import java.net.URI
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Keeps Firebase working on networks whose IPv6 is broken (2026-11-13).
 *
 * THE PROBLEM. Some Wi-Fi networks hand the phone an IPv6 address but cannot
 * actually route IPv6. Android then lists a host's IPv6 address first, and
 * Firebase's Java networking (Auth, Firestore, Messaging) connects to it and
 * waits — sign-in timed out at 35 s twice and Firestore reported "Could not
 * reach Cloud Firestore backend" on every start, while IPv4 to the very same
 * host connected instantly. Android ignores `java.net.preferIPv4Stack`, so
 * the older workaround in MainApplication never did anything.
 *
 * THE FIX. A tiny HTTPS tunnel on 127.0.0.1 that always dials out over IPv4
 * first, plus a [ProxySelector] that sends Firebase/Google traffic through
 * it — but ONLY while a live probe says "IPv6 is dead and IPv4 works". On a
 * healthy network the selector answers "direct" and nothing changes at all.
 * The tunnel is a plain CONNECT relay: TLS stays end-to-end between the
 * Firebase SDK and Google, so certificates and encryption are untouched.
 *
 * SAFETY. Listens on loopback only, accepts only CONNECT to port 443 of the
 * allow-listed hosts below (so it is not an open proxy for other apps), and
 * every selection also offers "direct" as a second choice, so if the tunnel
 * ever fails the SDKs fall back to exactly what they did before.
 */
object Ipv4FallbackProxy {
    private const val TAG = "Ipv4Fallback"
    private const val PROBE_HOST = "firestore.googleapis.com"
    private const val PROBE_TIMEOUT_MS = 1500
    private const val PROBE_TTL_MS = 60_000L
    private const val UPSTREAM_CONNECT_TIMEOUT_MS = 8000

    private val HOST_SUFFIXES = listOf(
        "googleapis.com", "google.com", "gstatic.com", "firebaseio.com",
        "firebaseapp.com", "app-measurement.com", "revenuecat.com",
    )

    private val installed = AtomicBoolean(false)
    private val probing = AtomicBoolean(false)
    private val firstProbeDone = CountDownLatch(1)
    @Volatile private var ipv6Dead = false
    @Volatile private var lastProbeAt = 0L
    @Volatile private var localProxy: Proxy? = null

    private val pool = Executors.newCachedThreadPool { r ->
        Thread(r, "ipv4-fallback").apply { isDaemon = true }
    }

    private fun allowed(host: String): Boolean {
        val h = host.lowercase()
        return HOST_SUFFIXES.any { h == it || h.endsWith(".$it") }
    }

    /** Call once, as early as possible in the process. Never throws. */
    fun install() {
        if (!installed.compareAndSet(false, true)) return
        try {
            val loopback = InetAddress.getByAddress(byteArrayOf(127, 0, 0, 1))
            val server = ServerSocket(0, 50, loopback)
            localProxy = Proxy(Proxy.Type.HTTP, InetSocketAddress(loopback, server.localPort))
            pool.execute { acceptLoop(server) }
            ProxySelector.setDefault(Selector(ProxySelector.getDefault()))
            probeAsync()
        } catch (t: Throwable) {
            Log.w(TAG, "install failed; networking left unchanged", t)
        }
    }

    /** Re-check whenever the phone changes network. Never throws. */
    fun watchNetwork(context: Context) {
        try {
            val cm = context.getSystemService(ConnectivityManager::class.java) ?: return
            cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) = probeAsync()
                override fun onLinkPropertiesChanged(network: Network, lp: LinkProperties) = probeAsync()
            })
        } catch (t: Throwable) {
            Log.w(TAG, "network watch unavailable; relying on timed re-probe", t)
        }
    }

    // ── Probe: is IPv6 dead while IPv4 works? ────────────────────────────────

    private fun probeAsync() {
        if (!probing.compareAndSet(false, true)) return
        try {
            pool.execute {
                try {
                    val dead = probe()
                    if (dead != ipv6Dead || lastProbeAt == 0L) {
                        Log.i(TAG, if (dead) "IPv6 is unreachable, IPv4 works -> routing Firebase over IPv4"
                        else "network healthy -> direct connections")
                    }
                    ipv6Dead = dead
                } catch (t: Throwable) {
                    ipv6Dead = false
                } finally {
                    lastProbeAt = SystemClock.elapsedRealtime()
                    firstProbeDone.countDown()
                    probing.set(false)
                }
            }
        } catch (t: Throwable) {
            probing.set(false)
        }
    }

    private fun probe(): Boolean {
        val addrs = try { InetAddress.getAllByName(PROBE_HOST) } catch (e: IOException) { return false }
        val v6 = addrs.firstOrNull { it is Inet6Address } ?: return false
        val v4 = addrs.firstOrNull { it is Inet4Address } ?: return false
        knownV4[PROBE_HOST] = addrs.filter { it is Inet4Address }
        val f6 = pool.submit<Boolean> { canConnect(v6) }
        val f4 = pool.submit<Boolean> { canConnect(v4) }
        val ok4 = f4.get()
        val ok6 = f6.get()
        return ok4 && !ok6
    }

    private fun canConnect(addr: InetAddress): Boolean = try {
        Socket(Proxy.NO_PROXY).use { it.connect(InetSocketAddress(addr, 443), PROBE_TIMEOUT_MS) }
        true
    } catch (t: Throwable) {
        false
    }

    private fun isIpv6Dead(): Boolean {
        if (SystemClock.elapsedRealtime() - lastProbeAt > PROBE_TTL_MS) probeAsync()
        // The very first request of the process may arrive before the first
        // probe has answered. Wait briefly for it (never on the UI thread) so
        // that request does not head straight into the IPv6 black hole.
        if (firstProbeDone.count > 0 && Looper.myLooper() != Looper.getMainLooper()) {
            try {
                firstProbeDone.await(PROBE_TIMEOUT_MS + 700L, TimeUnit.MILLISECONDS)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        }
        return ipv6Dead
    }

    // ── ProxySelector ────────────────────────────────────────────────────────

    private class Selector(private val previous: ProxySelector?) : ProxySelector() {
        override fun select(uri: URI?): List<Proxy> {
            val base: List<Proxy> = try {
                previous?.select(uri)
            } catch (t: Throwable) {
                null
            }?.takeIf { it.isNotEmpty() } ?: listOf(Proxy.NO_PROXY)

            try {
                val proxy = localProxy ?: return base
                val host = uri?.host ?: return base
                if (!"https".equals(uri.scheme, ignoreCase = true)) return base
                if (uri.port != -1 && uri.port != 443) return base
                if (!allowed(host)) return base
                // Respect a real proxy the user or their network configured.
                if (base.any { it.type() != Proxy.Type.DIRECT }) return base
                if (!isIpv6Dead()) return base
                return listOf(proxy, Proxy.NO_PROXY)
            } catch (t: Throwable) {
                return base
            }
        }

        override fun connectFailed(uri: URI?, sa: SocketAddress?, ioe: IOException?) {
            try {
                if (uri != null && sa != null && ioe != null) previous?.connectFailed(uri, sa, ioe)
            } catch (_: Throwable) {
            }
        }
    }

    // ── Loopback CONNECT tunnel ──────────────────────────────────────────────

    private fun acceptLoop(server: ServerSocket) {
        while (true) {
            val client = try {
                server.accept()
            } catch (e: IOException) {
                Log.w(TAG, "tunnel listener stopped", e)
                localProxy = null // selector goes back to "direct"
                return
            }
            try {
                pool.execute { handle(client) }
            } catch (t: Throwable) {
                closeQuietly(client)
            }
        }
    }

    private fun handle(client: Socket) {
        var upstream: Socket? = null
        try {
            client.soTimeout = 10_000
            val cin = client.getInputStream()
            val cout = client.getOutputStream()
            val requestLine = readHead(cin)?.substringBefore("\r\n")
            val parts = requestLine?.split(' ') ?: emptyList()
            if (parts.size < 3 || parts[0] != "CONNECT") {
                reply(cout, "405 Method Not Allowed"); closeQuietly(client); return
            }
            val target = parts[1]
            val host = target.substringBeforeLast(':')
            val port = target.substringAfterLast(':', "").toIntOrNull()
            if (port != 443 || !allowed(host)) {
                reply(cout, "403 Forbidden"); closeQuietly(client); return
            }
            upstream = connectIpv4First(host)
            if (upstream == null) {
                reply(cout, "502 Bad Gateway"); closeQuietly(client); return
            }
            client.soTimeout = 0
            reply(cout, "200 Connection established")
            val up = upstream
            pool.execute { pump(up.getInputStream(), cout, up, client) }
            pump(cin, up.getOutputStream(), client, up)
        } catch (t: Throwable) {
            closeQuietly(client)
            closeQuietly(upstream)
        }
    }

    /** Reads the request head one byte at a time so no tunnelled byte is consumed. */
    private fun readHead(input: InputStream): String? {
        val sb = StringBuilder()
        while (sb.length < 8192) {
            val b = input.read()
            if (b < 0) return null
            sb.append(b.toChar())
            if (sb.endsWith("\r\n\r\n")) return sb.toString()
        }
        return null
    }

    private fun reply(out: OutputStream, status: String) {
        out.write("HTTP/1.1 $status\r\n\r\n".toByteArray(Charsets.US_ASCII))
        out.flush()
    }

    /**
     * Last IPv4 addresses seen per host. On these networks DNS sometimes
     * answers with IPv6 addresses only (seen on a real device: 2 addresses,
     * both IPv6, both unreachable), so a v4 address that worked a moment ago
     * is kept and tried first.
     */
    private val knownV4 = java.util.concurrent.ConcurrentHashMap<String, List<InetAddress>>()

    private fun connectIpv4First(host: String): Socket? {
        val resolved: List<InetAddress> = try {
            InetAddress.getAllByName(host).toList()
        } catch (e: IOException) {
            emptyList()
        }
        val freshV4 = resolved.filter { it is Inet4Address }
        if (freshV4.isNotEmpty()) knownV4[host] = freshV4
        val v4 = if (freshV4.isNotEmpty()) freshV4 else (knownV4[host] ?: emptyList())
        val candidates = v4 + resolved.filter { it !is Inet4Address }
        if (candidates.isEmpty()) {
            Log.w(TAG, "tunnel: no address for $host (DNS failed, nothing cached)")
            return null
        }
        val errors = StringBuilder()
        for (addr in candidates) {
            val s = Socket(Proxy.NO_PROXY)
            try {
                // IPv6 is already known dead here; do not spend long on it.
                val timeout = if (addr is Inet4Address) UPSTREAM_CONNECT_TIMEOUT_MS else PROBE_TIMEOUT_MS
                s.connect(InetSocketAddress(addr, 443), timeout)
                s.tcpNoDelay = true
                return s
            } catch (t: Throwable) {
                errors.append(if (addr is Inet4Address) " v4:" else " v6:").append(t.javaClass.simpleName)
                closeQuietly(s)
            }
        }
        Log.w(TAG, "tunnel: $host unreachable (dns v4=${freshV4.size} cachedV4=${v4.size - freshV4.size} total=${candidates.size})$errors")
        return null
    }

    private fun pump(input: InputStream, output: OutputStream, a: Socket, b: Socket) {
        val buf = ByteArray(16 * 1024)
        try {
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                output.write(buf, 0, n)
                output.flush()
            }
        } catch (_: Throwable) {
        } finally {
            closeQuietly(a)
            closeQuietly(b)
        }
    }

    private fun closeQuietly(s: Socket?) {
        try {
            s?.close()
        } catch (_: Throwable) {
        }
    }
}
