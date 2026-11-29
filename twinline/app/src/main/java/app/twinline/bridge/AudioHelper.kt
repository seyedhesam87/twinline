package app.twinline.bridge

import android.media.AudioFormat
import android.media.AudioRecord
import java.io.DataInputStream
import java.io.DataOutputStream
import java.net.InetAddress
import java.net.Socket
import kotlin.math.abs
import kotlin.system.exitProcess

/**
 * Runs as the "shell" user (started over Wireless debugging by AdbSetup), because only that
 * identity may record the call audio. It connects back to the app on localhost and streams
 * 8 kHz mu-law packets (40 ms each). Commands from the app: 'S' start, 'X' stop.
 *
 * Packets to the app: type(1) | length(2) | bytes. Type 1 = audio, type 2 = status text.
 */
object AudioHelper {
    @Volatile
    private var generation = 0
    private lateinit var out: DataOutputStream

    @JvmStatic
    fun main(args: Array<String>) {
        if (args.size < 2) exitProcess(2)
        val port = args[0].toInt()
        val token = args[1]
        // Stay alive and keep reconnecting: this is what lets calls work over Bluetooth alone
        // after the one-time Wireless debugging setup. 'Q' from the app ends the helper.
        while (true) {
            try {
                val socket = Socket(InetAddress.getByName("127.0.0.1"), port)
                out = DataOutputStream(socket.getOutputStream().buffered(4096))
                out.write((token + "\n").toByteArray())
                out.flush()
                val input = DataInputStream(socket.getInputStream())
                info("helper started")
                while (true) {
                    when (input.read()) {
                        'S'.code -> {
                            val gen = ++generation
                            Thread({ capture(gen) }, "twinline-capture").start()
                        }
                        'X'.code -> generation++
                        'Q'.code -> exitProcess(0)
                        -1 -> break
                    }
                }
            } catch (e: Exception) {
                // app not listening yet or gone
            }
            generation++
            Thread.sleep(2000)
        }
    }

    @Synchronized
    private fun send(type: Int, data: ByteArray) {
        out.writeByte(type)
        out.writeShort(data.size)
        out.write(data)
        out.flush()
    }

    private fun info(text: String) {
        try {
            send(2, text.toByteArray().copyOf(minOf(text.toByteArray().size, 400)))
        } catch (e: Exception) {
            exitProcess(0)
        }
    }

    private fun alive(gen: Int) = gen == generation

    private enum class Result { ENDED, SILENT, FAILED }

    private fun capture(gen: Int) {
        val log = StringBuilder()
        try {
            for ((source, name) in SOURCES) {
                for (rate in RATES) {
                    if (!alive(gen)) return
                    val rec = try {
                        open(source, rate)
                    } catch (e: Throwable) {
                        log.append("$name@$rate: ${e.javaClass.simpleName} ${e.message}; ")
                        null
                    }
                    if (rec == null) {
                        if (!log.contains("$name@$rate")) log.append("$name@$rate: cannot open; ")
                        continue
                    }
                    when (stream(gen, rec, name, rate)) {
                        Result.ENDED -> return
                        Result.SILENT -> log.append("$name@$rate: silent; ")
                        Result.FAILED -> log.append("$name@$rate: read error; ")
                    }
                }
            }
            info("capture failed: $log")
        } catch (e: Throwable) {
            info("capture crashed: ${e.javaClass.simpleName} ${e.message}")
        }
    }

    private fun open(source: Int, rate: Int): AudioRecord? {
        val min = AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        if (min <= 0) return null
        val rec = AudioRecord.Builder()
            .setAudioSource(source)
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(rate)
                    .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
                    .build(),
            )
            .setBufferSizeInBytes(maxOf(min, rate / 25 * 2 * 4))
            .build()
        return if (rec.state == AudioRecord.STATE_INITIALIZED) rec else {
            rec.release()
            null
        }
    }

    private fun stream(gen: Int, rec: AudioRecord, name: String, rate: Int): Result {
        try {
            rec.startRecording()
            val frameSamples = rate / 25
            val factor = rate / 8000
            val pcm = ShortArray(frameSamples)
            var validated = false
            var silentFrames = 0
            var frames = 0
            var peak = 0
            while (alive(gen)) {
                var got = 0
                while (got < frameSamples && alive(gen)) {
                    val n = rec.read(pcm, got, frameSamples - got)
                    if (n <= 0) return Result.FAILED
                    got += n
                }
                if (got < frameSamples) break
                var nonZero = false
                for (s in pcm) if (s.toInt() != 0) { nonZero = true; break }
                if (!validated) {
                    if (nonZero) {
                        validated = true
                        info("capturing from $name at $rate Hz")
                    } else if (++silentFrames > 75) {
                        return Result.SILENT
                    } else continue
                }
                val packet = ByteArray(frameSamples / factor)
                for (i in packet.indices) {
                    var sum = 0
                    for (k in 0 until factor) sum += pcm[i * factor + k]
                    val v = sum / factor
                    if (abs(v) > peak) peak = abs(v)
                    packet[i] = MuLaw.encode(v)
                }
                send(1, packet)
                if (++frames % 100 == 0) {
                    info("capturing from $name, peak level $peak")
                    peak = 0
                }
            }
            return Result.ENDED
        } finally {
            try { rec.stop() } catch (e: Throwable) { /* ignore */ }
            rec.release()
        }
    }

    // VOICE_DOWNLINK = 3, VOICE_CALL = 4, REMOTE_SUBMIX = 8.
    private val SOURCES = listOf(3 to "VOICE_DOWNLINK", 4 to "VOICE_CALL", 8 to "REMOTE_SUBMIX")
    private val RATES = intArrayOf(8000, 16000, 48000)
}
