package app.twinline.bridge

/** Finds one-time codes in English and Persian/Arabic texts. */
object OtpExtractor {
    private val keywords = Regex(
        "(?i)(code|otp|verification|verify|password|passcode|pin|کد|رمز|تایید|تأیید|یکبار|یک‌بار)",
    )
    private val digits = Regex("(?<!\\d)(\\d{4,8})(?!\\d)")

    fun extract(body: String): String? {
        if (!keywords.containsMatchIn(body)) return null
        return digits.find(normalizeDigits(body))?.value
    }

    private fun normalizeDigits(s: String): String {
        val sb = StringBuilder(s.length)
        for (ch in s) {
            sb.append(
                when (ch) {
                    in '۰'..'۹' -> '0' + (ch - '۰') // Persian
                    in '٠'..'٩' -> '0' + (ch - '٠') // Arabic-Indic
                    else -> ch
                },
            )
        }
        return sb.toString()
    }
}
