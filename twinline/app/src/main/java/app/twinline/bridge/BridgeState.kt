package app.twinline.bridge

import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow

/** In-process state the UI observes. */
object BridgeState {
    val connected = MutableStateFlow(false)
    val peerName = MutableStateFlow<String?>(null)
    val audioInfo = MutableStateFlow("")

    fun reset() {
        connected.value = false
        peerName.value = null
        audioInfo.value = ""
    }
}

sealed interface BusEvent {
    data class Sms(val address: String, val body: String, val ts: Long, val sub: Int) : BusEvent
}

/** Lets manifest-registered receivers hand events to the running service. */
object BridgeBus {
    val events = MutableSharedFlow<BusEvent>(extraBufferCapacity = 64)

    fun emit(event: BusEvent) {
        events.tryEmit(event)
    }
}
