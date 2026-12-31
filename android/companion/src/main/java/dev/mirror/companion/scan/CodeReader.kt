package dev.mirror.companion.scan

import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.ReaderException
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader

/** Looks for a QR code in each picture of the camera. `found` runs on the camera's thread. */
class CodeReader(private val found: (String) -> Unit) : ImageAnalysis.Analyzer {
    override fun analyze(image: ImageProxy) = image.use {
        // Only the brightness: the first plane, one byte for each pixel, rows `rowStride` bytes apart.
        val plane = it.planes[0]
        val bytes = ByteArray(plane.buffer.remaining()).also(plane.buffer::get)
        read(bytes, plane.rowStride, it.width, it.height)?.let(found)
        Unit
    }

    companion object {
        private val hints = mapOf(DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE), DecodeHintType.TRY_HARDER to true)

        fun read(brightness: ByteArray, rowStride: Int, width: Int, height: Int): String? {
            // The last row may end without the padding of the others.
            if (width <= 0 || rowStride < width || brightness.size < rowStride.toLong() * (height - 1) + width) return null
            val whole = if (brightness.size >= rowStride * height) brightness else brightness.copyOf(rowStride * height)
            val source = PlanarYUVLuminanceSource(whole, rowStride, height, 0, 0, width, height, false)
            return try {
                QRCodeReader().decode(BinaryBitmap(HybridBinarizer(source)), hints).text
            } catch (_: ReaderException) {
                null
            }
        }
    }
}
