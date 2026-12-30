package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.AuthFrames
import org.junit.Assert.assertFalse
import org.junit.Test
import java.io.File
import java.util.regex.Pattern

class HostAgnosticCopyTest {

    @Test
    fun clientStringsHaveNoStandaloneMac() {
        val strings = loadStrings()
        for ((name, value) in strings) {
            assertFalse(
                "strings.xml entry $name contains standalone Mac: $value",
                hasStandaloneMac(value)
            )
        }
    }

    @Test
    fun displayActivityHasNoStandaloneMacLiterals() {
        val file = sequenceOf(
            File("src/main/java/com/dutoo/dutoo/DisplayActivity.kt"),
            File("app/src/main/java/com/dutoo/dutoo/DisplayActivity.kt")
        ).first { it.isFile }
        // Ban host-specific toast/copy string literals (FR-082 / S4).
        val pattern = Pattern.compile("\"([^\"]*)\"")
        val matcher = pattern.matcher(file.readText())
        while (matcher.find()) {
            val literal = matcher.group(1) ?: continue
            assertFalse(
                "DisplayActivity.kt has host-specific Mac literal: \"$literal\"",
                hasStandaloneMac(literal)
            )
        }
    }

    @Test
    fun herrMessagesHaveNoStandaloneMac() {
        val codes = listOf(
            AuthFrames.Herr.UNSUPPORTED_VERSION,
            AuthFrames.Herr.AUTH_REQUIRED,
            AuthFrames.Herr.PAIRING_CLOSED,
            AuthFrames.Herr.PAIRING_DENIED,
            AuthFrames.Herr.PAIRING_EXPIRED,
            AuthFrames.Herr.TOO_MANY_ATTEMPTS,
            AuthFrames.Herr.AUTH_FAILED,
            AuthFrames.Herr.BUSY,
            AuthFrames.Herr.RATE_LIMITED,
            AuthFrames.Herr.QR_INVALID,
            AuthFrames.Herr.QR_EXPIRED,
            AuthFrames.Herr.TOO_MANY_RECEIVERS,
            999
        )
        for (code in codes) {
            val msg = AuthFrames.herrMessage(code)
            assertFalse("herrMessage($code) has Mac: $msg", hasStandaloneMac(msg))
        }
        val named = AuthFrames.herrMessage(AuthFrames.Herr.PAIRING_DENIED, "Jordan's MacBook Pro")
        assertFalse(hasStandaloneMac(named))
    }

    private fun hasStandaloneMac(text: String): Boolean {
        val withoutMacBook = text.replace("MacBook", "")
        return withoutMacBook.contains("Mac")
    }

    private fun loadStrings(): Map<String, String> {
        val file = sequenceOf(
            File("src/main/res/values/strings.xml"),
            File("app/src/main/res/values/strings.xml")
        ).first { it.isFile }
        val text = file.readText()
        val pattern = Pattern.compile("""<string name="([^"]+)">([^<]*)</string>""")
        val matcher = pattern.matcher(text)
        val out = linkedMapOf<String, String>()
        while (matcher.find()) {
            out[matcher.group(1)] = matcher.group(2)
        }
        return out
    }
}
