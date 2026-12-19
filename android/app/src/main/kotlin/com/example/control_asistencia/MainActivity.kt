package com.example.control_asistencia

import android.app.Activity
import android.content.Intent
import android.content.pm.ShortcutManager
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

private const val QR_SHARE_CHANNEL = "pe.gob.iiap.attendance/qr_share"
private const val PDF_EXPORT_CHANNEL = "pe.gob.iiap.attendance/pdf_export"
private const val CREATE_PDF_REQUEST = 6418

class MainActivity : FlutterFragmentActivity() {
    private data class PdfExport(
        val bytes: ByteArray,
        val fileName: String,
        val result: MethodChannel.Result,
    )

    private var pendingPdfExport: PdfExport? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N_MR1) {
            getSystemService(ShortcutManager::class.java)?.removeAllDynamicShortcuts()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PDF_EXPORT_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "savePdf") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")
                val fileName = call.argument<String>("fileName")
                if (bytes == null || bytes.isEmpty() || fileName.isNullOrBlank()) {
                    result.error("INVALID_PDF", "El PDF está vacío o no tiene nombre.", null)
                    return@setMethodCallHandler
                }
                if (pendingPdfExport != null) {
                    result.error("EXPORT_BUSY", "Ya hay una exportación en curso.", null)
                    return@setMethodCallHandler
                }
                pendingPdfExport = PdfExport(bytes, fileName, result)
                try {
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/pdf"
                        putExtra(Intent.EXTRA_TITLE, fileName)
                    }
                    startActivityForResult(intent, CREATE_PDF_REQUEST)
                } catch (error: Exception) {
                    pendingPdfExport = null
                    result.error("PICKER_FAILED", error.message, null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, QR_SHARE_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "shareQrImage") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val imageBytes = call.argument<ByteArray>("image")
                if (imageBytes == null || imageBytes.isEmpty()) {
                    result.error("INVALID_IMAGE", "La imagen QR está vacía.", null)
                    return@setMethodCallHandler
                }

                try {
                    val shareDirectory = File(cacheDir, "qr_share").apply { mkdirs() }
                    val fileName = call.argument<String>("fileName")
                        ?.replace(Regex("[^A-Za-z0-9_.-]"), "_")
                        ?: "asistencia_qr.png"
                    val imageFile = File(shareDirectory, "${System.currentTimeMillis()}_$fileName")
                    imageFile.writeBytes(imageBytes)

                    val imageUri: Uri = FileProvider.getUriForFile(
                        this,
                        "${applicationContext.packageName}.fileprovider",
                        imageFile,
                    )
                    val shareIntent = Intent(Intent.ACTION_SEND).apply {
                        type = "image/png"
                        putExtra(Intent.EXTRA_STREAM, imageUri)
                        putExtra(Intent.EXTRA_TEXT, call.argument<String>("text") ?: "")
                        clipData = android.content.ClipData.newUri(contentResolver, "Código QR", imageUri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(Intent.createChooser(shareIntent, "Compartir código QR"))
                    result.success(null)
                } catch (error: Exception) {
                    result.error("SHARE_FAILED", error.message, null)
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != CREATE_PDF_REQUEST) return
        val export = pendingPdfExport ?: return
        if (resultCode != Activity.RESULT_OK) {
            pendingPdfExport = null
            export.result.success(null)
            return
        }
        val uri = data?.data
        if (uri == null) {
            pendingPdfExport = null
            export.result.error("MISSING_DESTINATION", "Android no devolvió el destino del PDF.", null)
            return
        }

        Thread {
            val saved = runCatching {
                val stream = contentResolver.openOutputStream(uri, "wt")
                    ?: throw java.io.IOException("No se pudo abrir el archivo de destino.")
                stream.use { it.write(export.bytes) }

                runCatching {
                    contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                        ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
                }.getOrNull() ?: export.fileName
            }
            runOnUiThread {
                pendingPdfExport = null
                saved.fold(
                    onSuccess = { export.result.success(it) },
                    onFailure = { export.result.error("WRITE_FAILED", it.message, null) },
                )
            }
        }.start()
    }
}
