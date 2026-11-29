package app.twinline.bridge

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.telephony.TelephonyManager
import androidx.core.content.ContextCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject

/**
 * Turns the system phone-state broadcast into {"t":"call","state":"ringing|active|idle",...}
 * events. Android often sends the ringing broadcast twice (first without a number);
 * duplicates are collapsed here.
 */
class CallMonitor(
    private val context: Context,
    private val contacts: ContactsReader,
    private val scope: CoroutineScope,
    private val onEvent: (JSONObject) -> Unit,
) {
    private var lastState: String? = null
    private var lastNumber: String? = null

    private val receiver = object : BroadcastReceiver() {
        @Suppress("DEPRECATION")
        override fun onReceive(c: Context, intent: Intent) {
            if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return
            val raw = intent.getStringExtra(TelephonyManager.EXTRA_STATE) ?: return
            val incoming = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER)
            val state = when (raw) {
                TelephonyManager.EXTRA_STATE_RINGING -> "ringing"
                TelephonyManager.EXTRA_STATE_OFFHOOK -> "active"
                TelephonyManager.EXTRA_STATE_IDLE -> "idle"
                else -> return
            }
            val number = if (state == "idle") null else (incoming ?: lastNumber)
            if (state == lastState && number == lastNumber) return
            lastState = state
            lastNumber = number
            val sub = intent.getIntExtra("android.telephony.extra.SUBSCRIPTION_INDEX", intent.getIntExtra("subscription", -1))
            val ts = System.currentTimeMillis()

            scope.launch {
                val name = withContext(Dispatchers.IO) { contacts.lookupName(number) }
                onEvent(
                    JSONObject()
                        .put("t", "call")
                        .put("state", state)
                        .put("number", number ?: JSONObject.NULL)
                        .put("name", name ?: JSONObject.NULL)
                        .put("sub", sub)
                        .put("ts", ts),
                )
            }
        }
    }

    fun register() {
        ContextCompat.registerReceiver(
            context,
            receiver,
            IntentFilter(TelephonyManager.ACTION_PHONE_STATE_CHANGED),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    fun unregister() {
        try {
            context.unregisterReceiver(receiver)
        } catch (e: IllegalArgumentException) {
            // already unregistered
        }
    }
}
