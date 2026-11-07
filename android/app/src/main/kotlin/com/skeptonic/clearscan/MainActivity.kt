package com.skeptonic.clearscan

import android.app.Activity
import android.content.Intent
import androidx.annotation.NonNull
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Bridges Google's ML Kit Document Scanner (GmsDocumentScanner) to Dart.
 * There is no maintained Flutter plugin for this specific API, so this is a
 * small hand-written platform channel (see DECISIONS.md).
 */
class MainActivity : FlutterActivity() {
    private val channelName = "com.skeptonic.clearscan/document_scanner"
    private var pendingResult: MethodChannel.Result? = null
    private val scanRequestCode = 7391

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "scanDocument" -> {
                    val pageLimit = call.argument<Int>("pageLimit") ?: 20
                    startScan(pageLimit, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun startScan(pageLimit: Int, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("BUSY", "A scan is already in progress", null)
            return
        }
        pendingResult = result
        val options = GmsDocumentScannerOptions.Builder()
            .setGalleryImportAllowed(true)
            .setPageLimit(pageLimit)
            .setResultFormats(
                GmsDocumentScannerOptions.RESULT_FORMAT_JPEG,
                GmsDocumentScannerOptions.RESULT_FORMAT_PDF
            )
            .setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL)
            .build()
        val scanner = GmsDocumentScanning.getClient(options)
        scanner.getStartScanIntent(this)
            .addOnSuccessListener { intentSender ->
                try {
                    startIntentSenderForResult(intentSender, scanRequestCode, null, 0, 0, 0, null)
                } catch (e: Exception) {
                    pendingResult?.error("LAUNCH_FAILED", e.message, null)
                    pendingResult = null
                }
            }
            .addOnFailureListener { e ->
                pendingResult?.error("START_FAILED", e.message, null)
                pendingResult = null
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != scanRequestCode) return
        val result = pendingResult
        pendingResult = null
        if (resultCode == Activity.RESULT_OK && data != null) {
            val scanningResult = GmsDocumentScanningResult.fromActivityResultIntent(data)
            if (scanningResult != null) {
                val pages = scanningResult.pages?.map { it.imageUri.toString() } ?: emptyList()
                val pdfUri = scanningResult.pdf?.uri?.toString()
                result?.success(
                    mapOf(
                        "pages" to pages,
                        "pdfUri" to pdfUri,
                        "cancelled" to false
                    )
                )
            } else {
                result?.error("NO_RESULT", "Scanner returned no result", null)
            }
        } else {
            result?.success(mapOf("pages" to emptyList<String>(), "pdfUri" to null, "cancelled" to true))
        }
    }
}
