package app.twinline.bridge

import android.content.Context
import android.telephony.SubscriptionManager
import org.json.JSONArray
import org.json.JSONObject

object SimInfo {
    /** {"t":"sims","items":[{"sub","slot","label","carrier"}]} */
    fun toJson(context: Context): JSONObject {
        val items = JSONArray()
        try {
            val sm = context.getSystemService(SubscriptionManager::class.java)
            sm?.activeSubscriptionInfoList?.sortedBy { it.simSlotIndex }?.forEach { info ->
                items.put(
                    JSONObject()
                        .put("sub", info.subscriptionId)
                        .put("slot", info.simSlotIndex)
                        .put("label", "SIM ${info.simSlotIndex + 1}")
                        .put("carrier", info.carrierName?.toString().orEmpty()),
                )
            }
        } catch (e: SecurityException) {
            // READ_PHONE_STATE not granted
        }
        return JSONObject().put("t", "sims").put("items", items)
    }
}
