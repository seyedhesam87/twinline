package app.twinline.bridge

import android.content.ContentResolver
import android.net.Uri
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.ContactsContract.PhoneLookup
import org.json.JSONArray
import org.json.JSONObject

class ContactsReader(private val resolver: ContentResolver) {

    /** All contacts that have at least one number: {"id","name","nums":[...]}. */
    fun readAll(): List<JSONObject> {
        val names = LinkedHashMap<Long, String>()
        val numbers = HashMap<Long, MutableList<String>>()
        try {
            val projection = arrayOf(Phone.CONTACT_ID, Phone.DISPLAY_NAME, Phone.NUMBER)
            resolver.query(Phone.CONTENT_URI, projection, null, null, "${Phone.DISPLAY_NAME} COLLATE LOCALIZED ASC")
                ?.use { c ->
                    while (c.moveToNext()) {
                        val id = c.getLong(0)
                        val number = c.getString(2)?.trim().orEmpty()
                        if (number.isEmpty()) continue
                        names.putIfAbsent(id, c.getString(1)?.trim().orEmpty().ifEmpty { number })
                        val list = numbers.getOrPut(id) { mutableListOf() }
                        if (number !in list) list += number
                    }
                }
        } catch (e: SecurityException) {
            return emptyList()
        }
        return names.map { (id, name) ->
            JSONObject()
                .put("id", id)
                .put("name", name)
                .put("nums", JSONArray(numbers[id].orEmpty()))
        }
    }

    fun lookupName(number: String?): String? {
        if (number.isNullOrBlank()) return null
        return try {
            val uri = Uri.withAppendedPath(PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number))
            resolver.query(uri, arrayOf(PhoneLookup.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0) else null
            }
        } catch (e: SecurityException) {
            null
        }
    }
}
