package app.twinline.bridge

import android.content.Context
import java.io.DataInputStream
import java.io.DataOutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket

/**
 * The app's end of the connection to the audio helper (see AudioHelper).
 *
 * The helper is started once, over Wireless debugging, and then keeps running and reconnecting
 * to this server on its own. From then on only Bluetooth is needed. If the helper is gone (the
 * phone was restarted) we try to start it again, which needs Wi-Fi with Wireless debugging on.
 */
class HelperLink(
    private val context: Context,
    private val onAudio: (ByteArray) -> Unit,
    private val report: (String) -> Unit,
) {
    @Volatile private var socket: Socket? = null
    @Volatile private var out: DataOutputStream? = null
    @Volatile private var server: ServerSocket? = null
    @Volatile private var closed = false
    @Volatile private var relaunching = false

    fun listen() {
        if (server != null) return
        AdbSetup.init(context)
        val s = try {
            ServerSocket(AdbSetup.helperPort(), 2, InetAddress.getByName("127.0.0.1"))
        } catch (e: Exception) {
            report("audio helper port busy: ${e.message}")
            return
        }
        server = s
        Thread({ acceptLoop(s) }, "twinline-helper-accept").start()
    }

    private fun acceptLoop(s: ServerSocket) {
        while (!closed) {
            try {
                val client = s.accept()
                val input = DataInputStream(client.getInputStream().buffered())
                val line = StringBuilder()
                client.soTimeout = 3000
                while (true) {
                    val b = input.read()
                    if (b < 0 || b == '\n'.code || line.length > 64) break
                    line.append(b.toChar())
                }
                client.soTimeout = 0
                if (line.toString() != AdbSetup.helperToken()) {
                    client.close()
                    continue
                }
                try { socket?.close() } catch (e: Exception) { /* ignore */ }
                socket = client
                out = DataOutputStream(client.getOutputStream())
                Thread({ readLoop(client, input) }, "twinline-helper-read").start()
            } catch (e: Exception) {
                if (closed) return
            }
        }
    }

    /** Tells the helper to capture. Starts the helper again first if it is not connected. */
    fun start() {
        listen()
        if (command('S')) return
        if (!AdbSetup.isPaired()) return
        if (relaunching) return
        relaunching = true
        Thread({
            try {
                AdbSetup.launchHelper(AdbSetup.helperPort(), AdbSetup.helperToken())
                // The helper connects back by itself; give it a moment, then ask again.
                for (i in 0 until 20) {
                    Thread.sleep(250)
                    if (out != null) break
                }
                if (!command('S')) report("the audio helper did not start")
            } catch (e: Throwable) {
                report("the helper is not running and cannot be started (turn on Wi-Fi and Wireless debugging once): ${e.message ?: e.javaClass.simpleName}")
            } finally {
                relaunching = false
            }
        }, "twinline-helper-start").start()
    }

    fun stop() {
        command('X')
    }

    fun release() {
        closed = true
        command('X')
        try { server?.close() } catch (e: Exception) { /* ignore */ }
        try { socket?.close() } catch (e: Exception) { /* ignore */ }
        server = null
        socket = null
        out = null
    }

    private fun command(c: Char): Boolean {
        val o = out ?: return false
        return try {
            o.write(c.code)
            o.flush()
            true
        } catch (e: Exception) {
            socket = null
            out = null
            false
        }
    }

    private fun readLoop(client: Socket, input: DataInputStream) {
        try {
            while (true) {
                val type = input.read()
                if (type < 0) break
                val len = input.readUnsignedShort()
                val data = ByteArray(len)
                input.readFully(data)
                if (type == 1) onAudio(data) else report(String(data))
            }
        } catch (e: Exception) {
            // helper gone
        }
        if (socket === client) {
            socket = null
            out = null
        }
    }
}
