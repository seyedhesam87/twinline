package app.twinline.bridge

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat

/** Restarts the link after a reboot, if this phone has been paired. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        if (!PairingStore(context).isPaired()) return
        try {
            ContextCompat.startForegroundService(context, Intent(context, BridgeService::class.java))
        } catch (e: Exception) {
            // Not allowed right now; the user can open the app to start it.
        }
    }
}
