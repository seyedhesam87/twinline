package app.twinline.bridge

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Handler
import android.os.Looper
import android.telephony.ServiceState
import android.telephony.SignalStrength
import android.telephony.SubscriptionInfo
import android.telephony.SubscriptionManager
import android.telephony.TelephonyCallback
import android.telephony.TelephonyManager
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * Watches the battery and the signal of every SIM and reports changes as
 * {"t":"status","battery":82,"charging":false,"sims":[{"sub","slot","carrier","level":0-4,"service":true}]}.
 * Updates are throttled and only sent when something actually changed.
 */
class StatusMonitor(
    private val context: Context,
    private val onStatus: (JSONObject) -> Unit,
) {
    private class SimState(val info: SubscriptionInfo) {
        var level = 0
        var service = true
        var callback: TelephonyCallback? = null
    }

    private val main = Handler(Looper.getMainLooper())
    private val subscriptions = context.getSystemService(SubscriptionManager::class.java)
    private val telephony = context.getSystemService(TelephonyManager::class.java)
    private val sims = LinkedHashMap<Int, SimState>()
    private var battery = -1
    private var charging = false
    private var lastSent = ""
    private var pending = false
    private var running = false

    private val batteryReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) = readBattery(intent)
    }

    private val subscriptionListener = object : SubscriptionManager.OnSubscriptionsChangedListener() {
        override fun onSubscriptionsChanged() = rebuildSims()
    }

    private val flush = Runnable {
        pending = false
        send(force = false)
    }

    fun start() {
        if (running) return
        running = true
        val sticky = ContextCompat.registerReceiver(
            context,
            batteryReceiver,
            IntentFilter(Intent.ACTION_BATTERY_CHANGED),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        sticky?.let { readBattery(it) }
        try {
            subscriptions?.addOnSubscriptionsChangedListener(context.mainExecutor, subscriptionListener)
        } catch (e: SecurityException) {
            // READ_PHONE_STATE not granted: battery still works.
        }
        rebuildSims()
    }

    fun stop() {
        if (!running) return
        running = false
        main.removeCallbacks(flush)
        try {
            context.unregisterReceiver(batteryReceiver)
        } catch (e: IllegalArgumentException) {
            // already gone
        }
        try {
            subscriptions?.removeOnSubscriptionsChangedListener(subscriptionListener)
        } catch (e: Exception) {
            // ignore
        }
        sims.values.forEach { unregister(it) }
        sims.clear()
    }

    /** Sends the current state now, even if nothing changed (used when the iPhone asks). */
    fun sendNow() {
        main.removeCallbacks(flush)
        pending = false
        send(force = true)
    }

    // ---- sources ---------------------------------------------------------------------------

    private fun readBattery(intent: Intent) {
        val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
        battery = if (level >= 0 && scale > 0) level * 100 / scale else -1
        val status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
        charging = status == BatteryManager.BATTERY_STATUS_CHARGING || status == BatteryManager.BATTERY_STATUS_FULL
        schedule()
    }

    private fun rebuildSims() {
        val current = try {
            subscriptions?.activeSubscriptionInfoList.orEmpty().sortedBy { it.simSlotIndex }
        } catch (e: SecurityException) {
            emptyList()
        }
        val ids = current.map { it.subscriptionId }.toSet()
        sims.keys.filter { it !in ids }.forEach { id -> sims.remove(id)?.let { unregister(it) } }
        for (info in current) {
            val existing = sims[info.subscriptionId]
            if (existing != null) continue
            val state = SimState(info)
            sims[info.subscriptionId] = state
            register(state)
        }
        schedule()
    }

    private fun register(state: SimState) {
        val tm = telephony?.createForSubscriptionId(state.info.subscriptionId) ?: return
        val callback = object : TelephonyCallback(),
            TelephonyCallback.SignalStrengthsListener,
            TelephonyCallback.ServiceStateListener {
            override fun onSignalStrengthsChanged(signalStrength: SignalStrength) {
                state.level = signalStrength.level.coerceIn(0, 4)
                schedule()
            }

            override fun onServiceStateChanged(serviceState: ServiceState) {
                state.service = serviceState.state == ServiceState.STATE_IN_SERVICE
                schedule()
            }
        }
        try {
            tm.registerTelephonyCallback(context.mainExecutor, callback)
            state.callback = callback
            // Initial values, in case no callback fires for a while.
            tm.signalStrength?.let { state.level = it.level.coerceIn(0, 4) }
            tm.serviceState?.let { state.service = it.state == ServiceState.STATE_IN_SERVICE }
        } catch (e: SecurityException) {
            // no permission
        }
    }

    private fun unregister(state: SimState) {
        val callback = state.callback ?: return
        try {
            telephony?.unregisterTelephonyCallback(callback)
        } catch (e: Exception) {
            // ignore
        }
        state.callback = null
    }

    // ---- output ----------------------------------------------------------------------------

    private fun schedule() {
        if (!running || pending) return
        pending = true
        main.postDelayed(flush, 1500)
    }

    private fun json(): JSONObject {
        val array = JSONArray()
        for (s in sims.values) {
            array.put(
                JSONObject()
                    .put("sub", s.info.subscriptionId)
                    .put("slot", s.info.simSlotIndex)
                    .put("carrier", s.info.carrierName?.toString().orEmpty())
                    .put("level", s.level)
                    .put("service", s.service),
            )
        }
        return JSONObject()
            .put("t", "status")
            .put("battery", if (battery >= 0) battery else JSONObject.NULL)
            .put("charging", charging)
            .put("sims", array)
    }

    fun snapshot(): JSONObject = json()

    private fun send(force: Boolean) {
        val out = json()
        val text = out.toString()
        if (!force && text == lastSent) return
        lastSent = text
        onStatus(out)
    }
}
