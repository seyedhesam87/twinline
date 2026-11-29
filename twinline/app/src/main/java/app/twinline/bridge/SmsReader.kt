package app.twinline.bridge

import android.content.ContentResolver
import android.os.Bundle
import android.provider.Telephony
import org.json.JSONObject

class SmsReader(
    private val resolver: ContentResolver,
    private val contacts: ContactsReader,
) {

    /** Texts newer than [since] (epoch millis), newest first, at most [limit]. */
    fun read(since: Long, limit: Int): List<JSONObject> {
        val projection = arrayOf(
            Telephony.Sms._ID,
            Telephony.Sms.ADDRESS,
            Telephony.Sms.BODY,
            Telephony.Sms.DATE,
            Telephony.Sms.TYPE,
            Telephony.Sms.SUBSCRIPTION_ID,
        )
        val args = Bundle().apply {
            putString(
                ContentResolver.QUERY_ARG_SQL_SELECTION,
                "${Telephony.Sms.DATE} > ? AND ${Telephony.Sms.TYPE} IN (" +
                    "${Telephony.Sms.MESSAGE_TYPE_INBOX}, ${Telephony.Sms.MESSAGE_TYPE_SENT})",
            )
            putStringArray(ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, arrayOf(since.toString()))
            putStringArray(ContentResolver.QUERY_ARG_SORT_COLUMNS, arrayOf(Telephony.Sms.DATE))
            putInt(ContentResolver.QUERY_ARG_SORT_DIRECTION, ContentResolver.QUERY_SORT_DIRECTION_DESCENDING)
            putInt(ContentResolver.QUERY_ARG_LIMIT, limit.coerceIn(1, 2000))
        }
        val nameCache = HashMap<String, String?>()
        val out = mutableListOf<JSONObject>()
        try {
            resolver.query(Telephony.Sms.CONTENT_URI, projection, args, null)?.use { c ->
                while (c.moveToNext()) {
                    val address = c.getString(1).orEmpty()
                    val body = c.getString(2).orEmpty()
                    val incoming = c.getInt(4) == Telephony.Sms.MESSAGE_TYPE_INBOX
                    val name = nameCache.getOrPut(address) { contacts.lookupName(address) }
                    out += SmsJson.build(
                        id = c.getLong(0).toString(),
                        address = address,
                        name = name,
                        body = body,
                        ts = c.getLong(3),
                        incoming = incoming,
                        sub = c.getInt(5),
                        live = false,
                    )
                }
            }
        } catch (e: SecurityException) {
            // READ_SMS not granted
        }
        return out
    }
}

object SmsJson {
    fun build(
        id: String,
        address: String,
        name: String?,
        body: String,
        ts: Long,
        incoming: Boolean,
        sub: Int,
        live: Boolean,
    ): JSONObject = JSONObject()
        .put("t", "sms")
        .put("id", id)
        .put("addr", address)
        .put("name", name ?: JSONObject.NULL)
        .put("body", body)
        .put("ts", ts)
        .put("dir", if (incoming) "in" else "out")
        .put("sub", sub)
        .put("otp", if (incoming) (OtpExtractor.extract(body) ?: JSONObject.NULL) else JSONObject.NULL)
        .put("live", live)
}
