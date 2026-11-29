package app.twinline.bridge

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.RemoteInput
import io.github.muntashirakon.adb.AbsAdbConnectionManager
import kotlinx.coroutines.flow.MutableStateFlow
import java.security.PrivateKey
import java.security.cert.Certificate
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Pairs with this phone's own Wireless debugging and starts the call-audio helper.
 *
 * Flow: the user turns on Wireless debugging and opens "Pair device with pairing code". We find
 * that pairing service on the network, show a notification with a text box, the user types the
 * 6-digit code there, and we pair. After that the app can connect by itself whenever a call
 * needs audio.
 */
object AdbSetup {
    sealed interface State {
        data object NotSetUp : State
        data object Searching : State
        data object WaitingForCode : State
        data object Pairing : State
        data object Ready : State
        data class Failed(val text: String) : State
    }

    val state = MutableStateFlow<State>(State.NotSetUp)

    private const val PREFS = "adb"
    private const val CHANNEL = "pairing"
    private const val NOTIF_ID = 2
    const val EXTRA_HOST = "host"
    const val EXTRA_PORT = "port"
    const val KEY_CODE = "code"

    private lateinit var app: Context
    private var manager: Manager? = null
    private var pairingListener: NsdManager.DiscoveryListener? = null

    private class Manager(private val key: PrivateKey, private val cert: Certificate) : AbsAdbConnectionManager() {
        init {
            setApi(Build.VERSION.SDK_INT)
        }

        override fun getPrivateKey(): PrivateKey = key
        override fun getCertificate(): Certificate = cert
        override fun getDeviceName(): String = "TwinLine"
    }

    fun init(context: Context) {
        app = context.applicationContext
        if (prefs().getBoolean("paired", false) && state.value == State.NotSetUp) state.value = State.Ready
    }

    /** The helper finds the app again on this port, with this secret, whenever it reconnects. */
    @Synchronized
    fun helperPort(): Int {
        var port = prefs().getInt("helper_port", 0)
        if (port == 0) {
            port = 20000 + java.security.SecureRandom().nextInt(30000)
            prefs().edit().putInt("helper_port", port).apply()
        }
        return port
    }

    @Synchronized
    fun helperToken(): String {
        var token = prefs().getString("helper_token", null)
        if (token == null) {
            token = ByteArray(16).also { java.security.SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it) }
            prefs().edit().putString("helper_token", token).apply()
        }
        return token
    }

    fun isPaired(): Boolean = prefs().getBoolean("paired", false)

    private fun prefs() = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    @Synchronized
    private fun manager(): Manager {
        manager?.let { return it }
        try {
            // TLS 1.3 for the Wireless debugging handshake.
            java.security.Security.insertProviderAt(org.conscrypt.Conscrypt.newProvider(), 1)
        } catch (e: Throwable) {
            // already installed or unavailable
        }
        val keys = AdbKeys.load(app)
        return Manager(keys.key, keys.cert).also { manager = it }
    }

    // ---- step 1: find the pairing dialog and show the notification ---------------------------

    fun beginPairing() {
        stopSearch()
        state.value = State.Searching
        val nsd = app.getSystemService(NsdManager::class.java)
        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(serviceType: String) {}
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                state.value = State.Failed("Could not look for the pairing dialog ($errorCode)")
            }
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
            override fun onDiscoveryStopped(serviceType: String) {}
            override fun onServiceLost(serviceInfo: NsdServiceInfo) {}
            @Suppress("DEPRECATION")
            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                nsd.resolveService(serviceInfo, object : NsdManager.ResolveListener {
                    override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) {}
                    override fun onServiceResolved(info: NsdServiceInfo) {
                        val host = info.host?.hostAddress ?: return
                        showCodeNotification(host, info.port)
                    }
                })
            }
        }
        pairingListener = listener
        nsd.discoverServices("_adb-tls-pairing._tcp.", NsdManager.PROTOCOL_DNS_SD, listener)
    }

    fun stopSearch() {
        val l = pairingListener ?: return
        pairingListener = null
        try {
            app.getSystemService(NsdManager::class.java).stopServiceDiscovery(l)
        } catch (e: Exception) {
            // not running
        }
    }

    private fun showCodeNotification(host: String, port: Int) {
        state.value = State.WaitingForCode
        val nm = app.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL, app.getString(R.string.pair_channel), NotificationManager.IMPORTANCE_HIGH),
        )
        val intent = Intent(app, AdbPairReceiver::class.java)
            .putExtra(EXTRA_HOST, host)
            .putExtra(EXTRA_PORT, port)
        val pending = PendingIntent.getBroadcast(
            app,
            port,
            intent,
            PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val input = RemoteInput.Builder(KEY_CODE).setLabel(app.getString(R.string.pair_code_hint)).build()
        val action = NotificationCompat.Action.Builder(R.drawable.ic_stat_link, app.getString(R.string.pair_enter_code), pending)
            .addRemoteInput(input)
            .build()
        val n = NotificationCompat.Builder(app, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_link)
            .setContentTitle(app.getString(R.string.pair_notif_title))
            .setContentText(app.getString(R.string.pair_notif_text))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(Notification.CATEGORY_STATUS)
            .addAction(action)
            .setOnlyAlertOnce(true)
            .build()
        if (app.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            nm.notify(NOTIF_ID, n)
        }
    }

    // ---- step 2: the user typed the code -----------------------------------------------------

    fun pair(host: String, port: Int, code: String) {
        state.value = State.Pairing
        notifyText(app.getString(R.string.pair_working))
        Thread({
            try {
                manager().pair(host, port, code.trim())
                prefs().edit().putBoolean("paired", true).apply()
                stopSearch()
                state.value = State.Ready
                notifyText(app.getString(R.string.pair_done))
                // Start the helper now, while Wireless debugging is on. After this only Bluetooth is needed.
                try {
                    launchHelper(helperPort(), helperToken())
                } catch (e: Throwable) {
                    state.value = State.Failed("helper: " + (e.message ?: e.javaClass.simpleName))
                }
            } catch (e: Throwable) {
                state.value = State.Failed(e.message ?: e.javaClass.simpleName)
                notifyText(app.getString(R.string.pair_failed))
                // Searching again re-posts the notification with the code box for the next try.
                beginPairing()
            }
        }, "twinline-pair").start()
    }

    private fun notifyText(text: String) {
        if (app.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val n = NotificationCompat.Builder(app, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_link)
            .setContentTitle(app.getString(R.string.pair_notif_title))
            .setContentText(text)
            .setOnlyAlertOnce(true)
            .setTimeoutAfter(8000)
            .build()
        app.getSystemService(NotificationManager::class.java).notify(NOTIF_ID, n)
    }

    // ---- step 3: start the helper as the shell user ------------------------------------------

    /** Connects to Wireless debugging, starts the helper and disconnects. Blocks; call off the main thread. */
    fun launchHelper(port: Int, token: String) {
        val m = manager()
        if (!m.isConnected) {
            val (host, adbPort) = discoverOnce("_adb-tls-connect._tcp.", 6000)
                ?: error("Wireless debugging is off or not on Wi-Fi")
            m.connect(host, adbPort)
            if (!m.isConnected) error("Could not connect to Wireless debugging")
        }
        val command = "CLASSPATH=\$(pm path ${app.packageName} | head -n1 | cut -d: -f2) " +
            "nohup app_process /system/bin --nice-name=twinline_audio app.twinline.bridge.AudioHelper $port $token " +
            ">/dev/null 2>&1 &"
        val stream = m.openStream("shell:$command")
        try {
            stream.openInputStream().readBytes()
        } catch (e: Exception) {
            // The shell returns right after starting the helper.
        } finally {
            try { stream.close() } catch (e: Exception) { /* ignore */ }
        }
        try { m.disconnect() } catch (e: Exception) { /* ignore */ }
    }

    @Suppress("DEPRECATION")
    private fun discoverOnce(type: String, timeoutMs: Long): kotlin.Pair<String, Int>? {
        val nsd = app.getSystemService(NsdManager::class.java)
        val latch = CountDownLatch(1)
        var found: kotlin.Pair<String, Int>? = null
        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(serviceType: String) {}
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) { latch.countDown() }
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
            override fun onDiscoveryStopped(serviceType: String) {}
            override fun onServiceLost(serviceInfo: NsdServiceInfo) {}
            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                nsd.resolveService(serviceInfo, object : NsdManager.ResolveListener {
                    override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) {}
                    override fun onServiceResolved(info: NsdServiceInfo) {
                        val host = info.host?.hostAddress ?: return
                        if (found == null) {
                            found = host to info.port
                            latch.countDown()
                        }
                    }
                })
            }
        }
        nsd.discoverServices(type, NsdManager.PROTOCOL_DNS_SD, listener)
        latch.await(timeoutMs, TimeUnit.MILLISECONDS)
        try { nsd.stopServiceDiscovery(listener) } catch (e: Exception) { /* ignore */ }
        return found
    }

    fun reset() {
        prefs().edit().remove("helper_port").remove("helper_token").apply()
        prefs().edit().putBoolean("paired", false).apply()
        state.value = State.NotSetUp
    }
}
