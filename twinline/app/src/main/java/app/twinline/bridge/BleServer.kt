package app.twinline.bridge

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import org.json.JSONObject

/**
 * BLE peripheral that the iPhone connects to.
 *
 * Handshake (see README): Android sends a hello frame with a random salt when the
 * iPhone subscribes, the iPhone answers with its own salt, both derive per-connection
 * keys from the pairing secret, and the iPhone's first encrypted message ("hello")
 * proves it knows the secret. Nothing is sent before that.
 *
 * All state lives on the main thread; GATT callbacks hop onto it.
 */
@SuppressLint("MissingPermission")
class BleServer(
    private val context: Context,
    private val pskProvider: () -> ByteArray?,
    private val listener: Listener,
) {
    interface Listener {
        fun onAuthenticated(peerName: String?)
        fun onDisconnected()
        fun onMessage(msg: JSONObject)
        fun onAudio(data: ByteArray)
    }

    private val handler = Handler(Looper.getMainLooper())
    private val manager = context.getSystemService(BluetoothManager::class.java)

    private var server: BluetoothGattServer? = null
    private var advertiser: BluetoothLeAdvertiser? = null
    private var tx: BluetoothGattCharacteristic? = null
    private var running = false

    @Volatile
    private var device: BluetoothDevice? = null
    private var mtu = 23
    private var notifyEnabled = false

    private val queue = ArrayDeque<ByteArray>()
    private var sending = false

    private var saltAndroid: ByteArray? = null
    private var session: Crypto.Session? = null
    private var authenticated = false
    private var reader = newReader()

    private val authTimeout = Runnable { disconnect() }

    private fun newReader() = FrameReader(onFrame = ::onFrame, onError = ::onProtocolError)

    // ---- lifecycle -------------------------------------------------------------------------

    fun start(): Boolean {
        val adapter = manager?.adapter ?: return false
        if (!adapter.isEnabled) return false
        val gatt = manager.openGattServer(context, callback) ?: return false
        server = gatt
        running = true

        val rx = BluetoothGattCharacteristic(
            Protocol.RX_UUID,
            BluetoothGattCharacteristic.PROPERTY_WRITE or BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE,
            BluetoothGattCharacteristic.PERMISSION_WRITE,
        )
        val txChar = BluetoothGattCharacteristic(
            Protocol.TX_UUID,
            BluetoothGattCharacteristic.PROPERTY_NOTIFY,
            BluetoothGattCharacteristic.PERMISSION_READ,
        )
        txChar.addDescriptor(
            BluetoothGattDescriptor(
                Protocol.CCCD_UUID,
                BluetoothGattDescriptor.PERMISSION_READ or BluetoothGattDescriptor.PERMISSION_WRITE,
            ),
        )
        tx = txChar

        val service = BluetoothGattService(Protocol.SERVICE_UUID, BluetoothGattService.SERVICE_TYPE_PRIMARY)
        service.addCharacteristic(rx)
        service.addCharacteristic(txChar)
        gatt.addService(service) // advertising starts in onServiceAdded
        return true
    }

    fun stop() {
        running = false
        handler.removeCallbacksAndMessages(null)
        advertiser?.stopAdvertising(advertiseCallback)
        advertiser = null
        server?.close()
        server = null
        device = null
        resetSession()
    }

    /** Thread-safe: queues an encrypted message for the iPhone. Dropped if not linked yet. */
    fun send(msg: JSONObject) {
        handler.post { sendNow(msg) }
    }

    // ---- advertising -----------------------------------------------------------------------

    private fun startAdvertising() {
        if (!running) return
        val adv = manager?.adapter?.bluetoothLeAdvertiser ?: run {
            handler.postDelayed(::startAdvertising, 5_000)
            return
        }
        advertiser = adv
        adv.stopAdvertising(advertiseCallback)
        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_BALANCED)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM)
            .setConnectable(true)
            .setTimeout(0)
            .build()
        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .addServiceUuid(ParcelUuid(Protocol.SERVICE_UUID))
            .build()
        adv.startAdvertising(settings, data, advertiseCallback)
    }

    private val advertiseCallback = object : AdvertiseCallback() {
        override fun onStartFailure(errorCode: Int) {
            // ADVERTISE_FAILED_ALREADY_STARTED is harmless; anything else, try again shortly.
            if (errorCode != ADVERTISE_FAILED_ALREADY_STARTED) {
                handler.postDelayed(::startAdvertising, 5_000)
            }
        }
    }

    // ---- GATT callbacks (binder threads) ---------------------------------------------------

    private val callback = object : BluetoothGattServerCallback() {
        override fun onConnectionStateChange(dev: BluetoothDevice, status: Int, newState: Int) {
            handler.post {
                if (newState == BluetoothProfile.STATE_CONNECTED) {
                    val current = device
                    if (current != null && current.address != dev.address) {
                        server?.cancelConnection(dev) // one iPhone at a time
                        return@post
                    }
                    device = dev
                    resetSession()
                    handler.postDelayed(authTimeout, 15_000)
                } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                    val current = device
                    if (current == null || current.address == dev.address) {
                        val wasLinked = authenticated
                        handler.removeCallbacks(authTimeout)
                        resetSession()
                        device = null
                        if (wasLinked) listener.onDisconnected()
                        startAdvertising()
                    }
                }
            }
        }

        override fun onServiceAdded(status: Int, service: BluetoothGattService) {
            if (status == BluetoothGatt.GATT_SUCCESS) handler.post { startAdvertising() }
        }

        override fun onMtuChanged(dev: BluetoothDevice, newMtu: Int) {
            handler.post { mtu = newMtu }
        }

        override fun onDescriptorWriteRequest(
            dev: BluetoothDevice,
            requestId: Int,
            descriptor: BluetoothGattDescriptor,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray,
        ) {
            val ok = descriptor.uuid == Protocol.CCCD_UUID && dev.address == device?.address
            if (responseNeeded) {
                server?.sendResponse(
                    dev,
                    requestId,
                    if (ok) BluetoothGatt.GATT_SUCCESS else BluetoothGatt.GATT_FAILURE,
                    0,
                    value,
                )
            }
            if (!ok) return
            val enable = value.contentEquals(BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
            handler.post {
                notifyEnabled = enable
                if (enable && saltAndroid == null) sendHello()
            }
        }

        override fun onCharacteristicWriteRequest(
            dev: BluetoothDevice,
            requestId: Int,
            characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray,
        ) {
            val ok = characteristic.uuid == Protocol.RX_UUID && dev.address == device?.address
            if (responseNeeded) {
                server?.sendResponse(
                    dev,
                    requestId,
                    if (ok) BluetoothGatt.GATT_SUCCESS else BluetoothGatt.GATT_FAILURE,
                    0,
                    null,
                )
            }
            if (!ok) return
            val copy = value.copyOf()
            handler.post { reader.feed(copy) }
        }

        override fun onNotificationSent(dev: BluetoothDevice, status: Int) {
            handler.post {
                sending = false
                pump()
            }
        }
    }

    // ---- protocol --------------------------------------------------------------------------

    private fun sendHello() {
        val salt = Crypto.randomBytes(Protocol.SALT_LEN)
        saltAndroid = salt
        enqueue(Framing.encode(Protocol.FRAME_HELLO, salt))
    }

    private fun onFrame(type: Byte, body: ByteArray) {
        when (type) {
            Protocol.FRAME_HELLO -> {
                val mine = saltAndroid
                val psk = pskProvider()
                if (mine == null || psk == null || body.size != Protocol.SALT_LEN || session != null) {
                    return onProtocolError()
                }
                session = Crypto.deriveSession(psk, saltPhone = body, saltAndroid = mine)
            }

            Protocol.FRAME_DATA -> {
                val s = session ?: return onProtocolError()
                val plain = s.opener.open(body) ?: return onProtocolError()
                val msg = try {
                    JSONObject(String(plain, Charsets.UTF_8))
                } catch (e: Exception) {
                    return onProtocolError()
                }
                if (!authenticated) {
                    if (msg.optString("t") != "hello") return onProtocolError()
                    authenticated = true
                    handler.removeCallbacks(authTimeout)
                    sendNow(
                        JSONObject()
                            .put("t", "ready")
                            .put("v", Protocol.VERSION)
                            .put("device", Build.MODEL),
                    )
                    listener.onAuthenticated(msg.optString("name").ifBlank { null })
                } else {
                    listener.onMessage(msg)
                }
            }

            Protocol.FRAME_AUDIO -> {
                val s = session ?: return onProtocolError()
                val plain = s.opener.open(body) ?: return onProtocolError()
                if (!authenticated) return onProtocolError()
                listener.onAudio(plain)
            }

            else -> onProtocolError()
        }
    }

    private fun onProtocolError() {
        disconnect()
    }

    private fun disconnect() {
        device?.let { server?.cancelConnection(it) }
    }

    /** Thread-safe: call audio. Dropped when the radio is behind, so the delay never grows. */
    fun sendAudio(data: ByteArray) {
        handler.post {
            val s = session ?: return@post
            if (!authenticated || queue.size > 40) return@post
            enqueue(Framing.encode(Protocol.FRAME_AUDIO, s.sealer.seal(data)))
        }
    }

    private fun sendNow(msg: JSONObject) {
        val s = session ?: return
        if (!authenticated) return
        val sealed = s.sealer.seal(msg.toString().toByteArray(Charsets.UTF_8))
        if (sealed.size + 1 > Protocol.MAX_FRAME) return
        enqueue(Framing.encode(Protocol.FRAME_DATA, sealed))
    }

    private fun resetSession() {
        saltAndroid = null
        session = null
        authenticated = false
        notifyEnabled = false
        mtu = 23
        queue.clear()
        sending = false
        reader = newReader()
    }

    // ---- outgoing chunks -------------------------------------------------------------------

    private fun enqueue(frame: ByteArray) {
        val chunk = (mtu - 3).coerceAtLeast(20)
        var off = 0
        while (off < frame.size) {
            val end = minOf(off + chunk, frame.size)
            queue.addLast(frame.copyOfRange(off, end))
            off = end
        }
        if (queue.size > 20_000) {
            onProtocolError()
            return
        }
        pump()
    }

    @Suppress("DEPRECATION")
    private fun pump() {
        if (sending || !notifyEnabled || queue.isEmpty()) return
        val dev = device ?: return
        val srv = server ?: return
        val ch = tx ?: return
        val chunk = queue.removeFirst()
        sending = true
        val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            srv.notifyCharacteristicChanged(dev, ch, false, chunk) == BluetoothStatusCodes.SUCCESS
        } else {
            ch.value = chunk
            srv.notifyCharacteristicChanged(dev, ch, false)
        }
        if (!ok) {
            sending = false
            queue.addFirst(chunk)
            handler.postDelayed(::pump, 50)
        }
    }
}
