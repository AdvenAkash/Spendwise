package app.spendwise.spendwise

object PaymentPattern {
    private val skip = Regex("""(?i)\b(otp|pin|password|code|request(?:ed)?|pending|failed|unsuccessful|declined|reversed|cashback|offer|processing|mandate|reminder|due|attempt|not|verification|collect|scheduled)\b""")
    private val outgoing = Regex("""(?i)\b(paid|debited|sent|spent)\b""")
    private val incoming = Regex("""(?i)\b(received|credited)\b""")
    private val amount = Regex("""(?i)(?:₹|\bINR\b|\bRs\.?)\s*((?:\d{1,3}(?:,\d{2})*,\d{3}|\d{1,3}(?:,\d{3})+|\d+)(?:\.\d{1,2})?)(?![\d,]|\.\d)""")

    fun parse(text: String): Pair<String, Boolean>? {
        if (text.length > 1024 || skip.containsMatchIn(text)) return null
        val credit = incoming.containsMatchIn(text)
        if (credit == outgoing.containsMatchIn(text)) return null
        val value = amount.findAll(text).singleOrNull()?.groupValues?.get(1)?.replace(",", "") ?: return null
        if (value.length > 18 || value.none { it in '1'..'9' }) return null
        return value to credit
    }
}
