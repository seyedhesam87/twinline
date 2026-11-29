package app.twinline.bridge

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

/**
 * Moves call audio between the phone call and the iPhone.
 *
 *  - Android -> iPhone: the capture process records the other person's voice.
 *  - iPhone -> Android: the iPhone's microphone arrives as mu-law packets and is played on
 *    the Android phone. With "speaker" on, the phone's loudspeaker plays it right next to
 *    its own microphone, which is the only way an ordinary app can put sound into a call.
 */
class AudioBridge(
    private val context: Context,
    private val sendAudio: (ByteArray) -> Unit,
    private val report: (String) -> Unit,
) {
    private val audioManager = context.getSystemService(AudioManager::class.java)
    private val queue = LinkedBlockingQueue<ByteArray>()
    private var track: AudioTrack? = null
    private var player: Thread? = null
    private var link: HelperLink? = null
    private var running = false
    private var savedSpeaker = false

    /** Opens the local port the audio helper connects to. Call once when the service starts. */
    @Synchronized
    fun prepare() {
        AdbSetup.init(context)
        val l = link ?: HelperLink(context, sendAudio, report).also { link = it }
        l.listen()
    }

    @Synchronized
    fun start(speaker: Boolean) {
        if (running) return
        running = true
        queue.clear()

        AdbSetup.init(context)
        if (AdbSetup.isPaired()) {
            val l = link ?: HelperLink(context, sendAudio, report).also { link = it }
            l.start()
            report("starting capture")
        } else {
            report("call audio is not set up: open TwinLine on the Android phone and set it up")
        }

        startPlayback(speaker)
    }

    @Suppress("DEPRECATION")
    private fun startPlayback(speaker: Boolean) {
        savedSpeaker = audioManager.isSpeakerphoneOn
        if (speaker) audioManager.isSpeakerphoneOn = true
        val rate = 8000
        val minBuf = AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val t = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(rate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build(),
            )
            .setTransferMode(AudioTrack.MODE_STREAM)
            .setBufferSizeInBytes(maxOf(minBuf, rate * 2 / 4))
            .build()
        t.play()
        track = t
        player = Thread({
            val pcm = ShortArray(320)
            while (running) {
                val packet = queue.poll(200, TimeUnit.MILLISECONDS) ?: continue
                val n = minOf(packet.size, pcm.size)
                for (i in 0 until n) pcm[i] = MuLaw.decode(packet[i])
                t.write(pcm, 0, n)
            }
        }, "twinline-playback").also { it.start() }
    }

    /** A packet from the iPhone microphone. */
    fun onUplink(data: ByteArray) {
        if (!running) return
        // Keep the delay small: drop the oldest audio when we fall behind (more than ~400 ms).
        while (queue.size > 10) queue.poll()
        queue.offer(data)
    }

    @Suppress("DEPRECATION")
    @Synchronized
    fun stop() {
        if (!running) return
        running = false
        link?.stop()
        try {
            player?.join(300)
        } catch (e: InterruptedException) {
            // ignore
        }
        player = null
        track?.let {
            try {
                it.stop()
            } catch (e: IllegalStateException) {
                // already stopped
            }
            it.release()
        }
        track = null
        audioManager.isSpeakerphoneOn = savedSpeaker
        queue.clear()
    }

    @Synchronized
    fun release() {
        stop()
        link?.release()
        link = null
    }
}
