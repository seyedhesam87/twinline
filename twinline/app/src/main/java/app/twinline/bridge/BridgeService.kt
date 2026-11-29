package app.twinline.bridge

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject

/** Foreground service that keeps the BLE link up while the phone sits in the bag. */
class BridgeService : Service(), BleServer.Listener {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private lateinit var store: PairingStore
    private lateinit var contacts: ContactsReader
    private var ble: BleServer? = null
    private var commands: CommandHandler? = null
    private var calls: CallMonitor? = null
    private var status: StatusMonitor? = null
    private var audio: AudioBridge? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        store = PairingStore(this)
        contacts = ContactsReader(contentResolver)
        createChannel()
        try {
            ServiceCompat.startForeground(
                this,
                NOTIF_ID,
                notification(connected = false),
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
            )
        } catch (e: Exception) {
            // Missing Bluetooth permission or not allowed to start from here.
            stopSelf()
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!store.isPaired()) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (ble == null) startLink()
        return START_STICKY
    }

    private fun startLink() {
        val server = BleServer(this, pskProvider = { store.psk() }, listener = this)
        val monitorStatus = StatusMonitor(this) { server.send(it) }
        status = monitorStatus
        val handler = CommandHandler(this, scope, contacts, status = { monitorStatus.snapshot() }) { server.send(it) }
        ble = server
        commands = handler

        audio = AudioBridge(
            this,
            sendAudio = { server.sendAudio(it) },
            report = { text ->
                BridgeState.audioInfo.value = text
                server.send(JSONObject().put("t", "audio_state").put("info", text))
            },
        )
        audio?.prepare()
        val monitor = CallMonitor(this, contacts, scope) { event ->
            if (event.optString("state") == "idle") audio?.stop()
            server.send(event)
        }
        monitor.register()
        calls = monitor
        monitorStatus.start()

        scope.launch {
            BridgeBus.events.collect { event ->
                if (event is BusEvent.Sms) forwardSms(server, event)
            }
        }

        if (!server.start()) {
            // Bluetooth is off. The UI shows a hint; the service stays up so a restart is cheap.
            updateNotification(connected = false)
        }
    }

    private suspend fun forwardSms(server: BleServer, e: BusEvent.Sms) {
        val name = withContext(Dispatchers.IO) { contacts.lookupName(e.address) }
        server.send(
            SmsJson.build(
                id = "live-${e.ts}-${e.address.hashCode()}",
                address = e.address,
                name = name,
                body = e.body,
                ts = e.ts,
                incoming = true,
                sub = e.sub,
                live = true,
            ),
        )
    }

    // ---- BleServer.Listener (main thread) ---------------------------------------------------

    override fun onAuthenticated(peerName: String?) {
        store.markConfirmed()
        BridgeState.peerName.value = peerName
        BridgeState.connected.value = true
        updateNotification(connected = true)
        ble?.send(SimInfo.toJson(this))
        status?.sendNow()
    }

    override fun onDisconnected() {
        audio?.stop()
        BridgeState.connected.value = false
        BridgeState.peerName.value = null
        updateNotification(connected = false)
    }

    override fun onMessage(msg: JSONObject) {
        if (msg.optString("t") == "audio") {
            if (msg.optBoolean("on")) audio?.start(msg.optBoolean("speaker", true)) else audio?.stop()
            return
        }
        commands?.handle(msg)
    }

    override fun onAudio(data: ByteArray) {
        audio?.onUplink(data)
    }

    // ---- teardown ---------------------------------------------------------------------------

    override fun onDestroy() {
        calls?.unregister()
        status?.stop()
        status = null
        audio?.release()
        audio = null
        ble?.stop()
        ble = null
        scope.cancel()
        BridgeState.reset()
        super.onDestroy()
    }

    // ---- notification -----------------------------------------------------------------------

    private fun createChannel() {
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.notif_channel),
            NotificationManager.IMPORTANCE_LOW,
        )
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private fun notification(connected: Boolean): Notification {
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_link)
            .setContentTitle(getString(R.string.notif_title))
            .setContentText(getString(if (connected) R.string.notif_connected else R.string.notif_waiting))
            .setContentIntent(open)
            .setOngoing(true)
            .setSilent(true)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .build()
    }

    private fun updateNotification(connected: Boolean) {
        getSystemService(NotificationManager::class.java).notify(NOTIF_ID, notification(connected))
    }

    private companion object {
        const val CHANNEL_ID = "link"
        const val NOTIF_ID = 1
    }
}
