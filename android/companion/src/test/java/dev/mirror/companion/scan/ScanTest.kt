package dev.mirror.companion.scan

import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ScanTest {
    private val text = "WIFI:T:ADB;S:mirror-AbCdEfGh;P:abcdefgh12345678;;"

    @Test fun onlyTheMacsCodeCounts() {
        assertEquals(ScannedCode("mirror-AbCdEfGh", "abcdefgh12345678"), ScannedCode.read(text))
        for (other in listOf("", "https://example.com", "WIFI:T:WPA;S:Home;P:secret;;", "WIFI:T:ADB;S:studio-abc;P:abcdefgh12345678;;",
            "$text ", "WIFI:T:ADB;S:mirror-Ab;dEfGh;P:abcdefgh12345678;;")) assertNull(other, ScannedCode.read(other))
    }

    @Test fun thePasswordIsForThisNameAndTwoMinutes() {
        var now = 1000L
        val keeper = CodeKeeper { now }
        assertNull(keeper.password("mirror-AbCdEfGh"))
        keeper.keep(ScannedCode.read(text)!!)
        assertEquals("abcdefgh12345678", keeper.password("mirror-AbCdEfGh"))
        assertNull(keeper.password("mirror-other"))
        assertNull(keeper.password(null))
        now += CodeKeeper.LIFE_MS
        assertNull(keeper.password("mirror-AbCdEfGh"))
    }

    @Test fun readsAPictureOfTheCamera() {
        val code = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, 300, 300)
        val (width, height, stride) = Triple(640, 480, 704)
        // The last row is short, as Android gives it. Turned by 90 degrees, as the sensor lies in a phone.
        val bytes = ByteArray(stride * (height - 1) + width) { 120 }
        for (y in 0 until 300) for (x in 0 until 300) bytes[(y + 90) * stride + x + 170] = if (code[y, 299 - x]) 20 else (230).toByte()
        assertEquals(text, CodeReader.read(bytes, stride, width, height))
        assertNull(CodeReader.read(ByteArray(stride * height), stride, width, height))
        assertNull(CodeReader.read(ByteArray(10), stride, width, height))
    }
}
