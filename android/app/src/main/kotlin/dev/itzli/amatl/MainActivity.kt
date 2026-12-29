package dev.itzli.amatl

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import kotlin.concurrent.thread
import kotlin.math.min

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "amatl/files").setMethodCallHandler { call, result ->
            if (call.method != "pdf") return@setMethodCallHandler result.notImplemented()
            val pdf = File(call.argument<String>("path")!!)
            val dir = File(call.argument<String>("dir")!!)
            val name = call.argument<String>("name")!!
            val width = call.argument<Int>("width")!!
            thread {
                val made = mutableListOf<File>()
                try {
                    val pages = render(pdf, dir, name, width, made)
                    runOnUiThread { result.success(pages) }
                } catch (e: Throwable) {
                    made.forEach { it.delete() }
                    val why = when (e) {
                        is SecurityException -> "está protegido con contraseña"
                        is OutOfMemoryError -> "no hay memoria suficiente"
                        else -> "el PDF está dañado o no se pudo guardar"
                    }
                    runOnUiThread { result.error("pdf", why, e.toString()) }
                }
            }
        }
    }

    /** Each page as a JPEG in `dir`; `made` gets the files as they are created. */
    private fun render(pdf: File, dir: File, name: String, width: Int, made: MutableList<File>): List<Map<String, Any>> =
        ParcelFileDescriptor.open(pdf, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            PdfRenderer(fd).use { doc ->
                (0 until doc.pageCount).map { i ->
                    doc.openPage(i).use { page ->
                        // Very long pages, narrower.
                        val scale = min(width.toFloat() / page.width, width * 4f / page.height)
                        val bitmap = Bitmap.createBitmap(
                            (page.width * scale).toInt().coerceAtLeast(1),
                            (page.height * scale).toInt().coerceAtLeast(1),
                            Bitmap.Config.ARGB_8888,
                        )
                        bitmap.eraseColor(Color.WHITE)
                        page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        val file = File(dir, "$name-${i + 1}.jpg")
                        made += file
                        file.outputStream().use {
                            if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 85, it)) throw IOException("JPEG")
                        }
                        val ratio = bitmap.width.toDouble() / bitmap.height
                        bitmap.recycle()
                        mapOf("file" to file.name, "ratio" to ratio)
                    }
                }
            }
        }
}
