package app.spendwise.spendwise

import org.junit.Assert.*
import org.junit.Test

class PaymentPatternTest {
    @Test fun recognizesCompletedPayments() {
        assertEquals("125000.75" to false, PaymentPattern.parse("Paid ₹1,25,000.75 to shop"))
        assertEquals("450" to true, PaymentPattern.parse("Received Rs. 450"))
        assertEquals("21.00" to false, PaymentPattern.parse("INR 21.00 debited"))
    }
    @Test fun rejectsSensitiveOrAmbiguousMessages() {
        for (text in listOf("OTP for ₹120 paid", "Paid ₹0", "Paid ₹12.345",
            "Paid ₹20 received ₹30", "Paid ₹20 balance ₹100", "Payment request ₹4",
            "₹5 sent pending", "₹100 debited failed", "PIN for payment ₹89", "₹34 sent not received")) {
            assertNull(PaymentPattern.parse(text))
        }
    }
}
