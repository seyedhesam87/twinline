package app.twinline.bridge

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.RemoteInput

/** Receives the pairing code typed into the notification. */
class AdbPairReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        AdbSetup.init(context)
        val code = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(AdbSetup.KEY_CODE)?.toString()?.trim()
        val host = intent.getStringExtra(AdbSetup.EXTRA_HOST)
        val port = intent.getIntExtra(AdbSetup.EXTRA_PORT, -1)
        if (code.isNullOrEmpty() || host == null || port < 0) return
        AdbSetup.pair(host, port, code)
    }
}
