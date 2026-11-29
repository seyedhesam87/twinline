package app.twinline.bridge

import android.content.Context
import android.net.Uri
import android.os.Bundle
import android.telecom.PhoneAccountHandle
import android.telecom.TelecomManager
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

/** Executes requests from the iPhone. Every request may carry an "id" that the reply echoes. */
class CommandHandler(
    private val context: Context,
    private val scope: CoroutineScope,
    private val contacts: ContactsReader,
    private val status: () -> JSONObject,
    private val send: (JSONObject) -> Unit,
) {
    private val smsReader = SmsReader(context.contentResolver, contacts)

    fun handle(msg: JSONObject) {
        val id = msg.optString("id").ifEmpty { null }
        when (msg.optString("t")) {
            "ping" -> send(JSONObject().put("t", "pong").putIfId(id))
            "get_sims" -> send(SimInfo.toJson(context))
            "get_status" -> send(status())
            "get_contacts" -> scope.launch(Dispatchers.IO) { sendContacts() }
            "get_sms" -> scope.launch(Dispatchers.IO) {
                sendSms(msg.optLong("since", 0L), msg.optInt("limit", 200))
            }
            "send_sms" -> reply(id) { sendText(msg.optString("to"), msg.optString("body"), msg.optInt("sub", -1)) }
            "dial" -> reply(id) { dial(msg.optString("number"), msg.optInt("sub", -1)) }
            "answer" -> reply(id) { telecom().acceptRingingCall() }
            "hangup" -> reply(id) {
                @Suppress("DEPRECATION")
                check(telecom().endCall()) { "no call to end" }
            }
            else -> reply(id) { error("unknown command") }
        }
    }

    // ---- bulk sync -------------------------------------------------------------------------

    private fun sendContacts() {
        val all = contacts.readAll()
        val chunks = all.chunked(50).ifEmpty { listOf(emptyList()) }
        chunks.forEachIndexed { i, items ->
            send(
                JSONObject()
                    .put("t", "contacts")
                    .put("seq", i)
                    .put("last", i == chunks.lastIndex)
                    .put("items", JSONArray(items)),
            )
        }
    }

    private fun sendSms(since: Long, limit: Int) {
        val all = smsReader.read(since, limit)
        val chunks = all.chunked(30).ifEmpty { listOf(emptyList()) }
        chunks.forEachIndexed { i, items ->
            send(
                JSONObject()
                    .put("t", "sms_batch")
                    .put("seq", i)
                    .put("last", i == chunks.lastIndex)
                    .put("items", JSONArray(items)),
            )
        }
    }

    // ---- actions ---------------------------------------------------------------------------

    private fun sendText(to: String, body: String, sub: Int) {
        require(to.isNotBlank() && to.all { it.isDigit() || it in "+-() " }) { "bad number" }
        require(body.isNotEmpty()) { "empty text" }
        val base = context.getSystemService(SmsManager::class.java)
        val sm = if (sub >= 0) base.createForSubscriptionId(sub) else base
        val parts = sm.divideMessage(body)
        if (parts.size > 1) {
            sm.sendMultipartTextMessage(to, null, parts, null, null)
        } else {
            sm.sendTextMessage(to, null, body, null, null)
        }
    }

    private fun telecom(): TelecomManager = context.getSystemService(TelecomManager::class.java)

    private fun dial(number: String, sub: Int) {
        require(number.isNotBlank() && number.all { it.isDigit() || it in "+*#" }) { "bad number" }
        val extras = Bundle()
        if (sub >= 0) accountFor(sub)?.let { extras.putParcelable(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, it) }
        telecom().placeCall(Uri.fromParts("tel", number, null), extras)
    }

    /**
     * Best effort: Telecom account ids are the subscription id on most phones. If not,
     * fall back to slot order, which matches on most dual-SIM devices.
     */
    private fun accountFor(sub: Int): PhoneAccountHandle? {
        return try {
            val handles = telecom().callCapablePhoneAccounts
            handles.firstOrNull { it.id == sub.toString() } ?: run {
                val subs = context.getSystemService(SubscriptionManager::class.java)
                    ?.activeSubscriptionInfoList?.sortedBy { it.simSlotIndex }.orEmpty()
                val index = subs.indexOfFirst { it.subscriptionId == sub }
                if (index >= 0 && subs.size == handles.size) handles[index] else null
            }
        } catch (e: SecurityException) {
            null
        }
    }

    // ---- helpers ---------------------------------------------------------------------------

    private fun reply(id: String?, block: () -> Unit) {
        val out = JSONObject().put("t", "result").putIfId(id, key = "re")
        try {
            block()
            out.put("ok", true)
        } catch (e: Exception) {
            out.put("ok", false).put("err", e.message ?: e.javaClass.simpleName)
        }
        send(out)
    }

    private fun JSONObject.putIfId(id: String?, key: String = "id"): JSONObject {
        if (id != null) put(key, id)
        return this
    }
}
