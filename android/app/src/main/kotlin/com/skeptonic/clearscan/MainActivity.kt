package com.skeptonic.clearscan

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.annotation.NonNull
import androidx.documentfile.provider.DocumentFile
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Two small hand-written platform channels, since there's no maintained
 * Flutter plugin for either:
 *  - Google's ML Kit Document Scanner (GmsDocumentScanner).
 *  - Picking/writing into a user-chosen folder via the Storage Access
 *    Framework (ACTION_OPEN_DOCUMENT_TREE), for the "export to a folder I
 *    choose" feature.
 * See DECISIONS.md.
 */
class MainActivity : FlutterActivity() {
    private val scannerChannelName = "com.skeptonic.clearscan/document_scanner"
    private val folderChannelName = "com.skeptonic.clearscan/folder_storage"

    private var pendingScanResult: MethodChannel.Result? = null
    private var pendingFolderResult: MethodChannel.Result? = null

    private val scanRequestCode = 7391
    private val pickFolderRequestCode = 7392

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, scannerChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "scanDocument" -> {
                    val pageLimit = call.argument<Int>("pageLimit") ?: 20
                    startScan(pageLimit, result)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, folderChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickFolder" -> pickFolder(result)
                "folderDisplayName" -> {
                    val uri = call.argument<String>("uri")
                    result.success(folderDisplayName(uri))
                }
                "writeFile" -> {
                    val treeUri = call.argument<String>("treeUri")
                    val fileName = call.argument<String>("fileName")
                    val sourcePath = call.argument<String>("sourcePath")
                    val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                    if (treeUri == null || fileName == null || sourcePath == null) {
                        result.error("BAD_ARGS", "treeUri, fileName and sourcePath are required", null)
                    } else {
                        result.success(writeFile(treeUri, fileName, sourcePath, mimeType))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    // ---- Document Scanner ----

    private fun startScan(pageLimit: Int, result: MethodChannel.Result) {
        if (pendingScanResult != null) {
            result.error("BUSY", "A scan is already in progress", null)
            return
        }
        pendingScanResult = result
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
                    pendingScanResult?.error("LAUNCH_FAILED", e.message, null)
                    pendingScanResult = null
                }
            }
            .addOnFailureListener { e ->
                pendingScanResult?.error("START_FAILED", e.message, null)
                pendingScanResult = null
            }
    }

    // ---- Folder picking / writing (Storage Access Framework) ----

    private fun pickFolder(result: MethodChannel.Result) {
        if (pendingFolderResult != null) {
            result.error("BUSY", "A folder picker is already open", null)
            return
        }
        pendingFolderResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        try {
            startActivityForResult(intent, pickFolderRequestCode)
        } catch (e: Exception) {
            pendingFolderResult?.error("LAUNCH_FAILED", e.message, null)
            pendingFolderResult = null
        }
    }

    private fun folderDisplayName(uriString: String?): String? {
        if (uriString == null) return null
        return try {
            DocumentFile.fromTreeUri(this, Uri.parse(uriString))?.name
        } catch (e: Exception) {
            null
        }
    }

    /** Writes [sourcePath]'s bytes into a file named [fileName] inside the folder tree at [treeUriString]. */
    private fun writeFile(treeUriString: String, fileName: String, sourcePath: String, mimeType: String): Boolean {
        return try {
            val treeUri = Uri.parse(treeUriString)
            val dir = DocumentFile.fromTreeUri(this, treeUri) ?: return false
            // Replace an existing file with the same name so repeated
            // exports of the same scan don't pile up duplicates.
            dir.findFile(fileName)?.delete()
            val target = dir.createFile(mimeType, fileName) ?: return false
            contentResolver.openOutputStream(target.uri)?.use { out ->
                File(sourcePath).inputStream().use { input -> input.copyTo(out) }
            }
            true
        } catch (e: Exception) {
            false
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            scanRequestCode -> handleScanResult(resultCode, data)
            pickFolderRequestCode -> handleFolderPickResult(resultCode, data)
        }
    }

    private fun handleScanResult(resultCode: Int, data: Intent?) {
        val result = pendingScanResult
        pendingScanResult = null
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

    private fun handleFolderPickResult(resultCode: Int, data: Intent?) {
        val result = pendingFolderResult
        pendingFolderResult = null
        if (resultCode == Activity.RESULT_OK && data?.data != null) {
            val uri = data.data!!
            contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            )
            result?.success(uri.toString())
        } else {
            result?.success(null)
        }
    }
}
