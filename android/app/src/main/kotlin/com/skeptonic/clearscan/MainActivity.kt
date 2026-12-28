package com.skeptonic.clearscan

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract
import androidx.documentfile.provider.DocumentFile
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** Native features Flutter has no suitable plugin for, one channel each. */
class MainActivity : FlutterActivity() {
    private var pendingScan: MethodChannel.Result? = null
    private var pendingFolder: MethodChannel.Result? = null

    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainThread = Handler(Looper.getMainLooper())
    private var handwriting: HandwritingRecognizer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        fun channel(name: String, handler: MethodChannel.MethodCallHandler) =
            MethodChannel(messenger, "com.skeptonic.clearscan/$name").setMethodCallHandler(handler)

        channel("document_scanner") { call, result ->
            if (call.method == "scanDocument") startScan(call.argument<Int>("pageLimit")!!, result)
            else result.notImplemented()
        }
        channel("folder_storage") { call, result ->
            when (call.method) {
                "pickFolder" -> pickFolder(result)
                "folderDisplayName" -> inBackground(result) { folder(call.argument("uri"))?.name }
                "writeFile" -> inBackground(result) { writeFile(call) }
                else -> result.notImplemented()
            }
        }
        channel("contacts") { call, result ->
            if (call.method == "add") addContact(call, result) else result.notImplemented()
        }
        channel("handwriting") { call, result ->
            when (call.method) {
                "recognizeLine" -> inBackground(result) {
                    val engine = handwriting ?: HandwritingRecognizer(applicationContext).also { handwriting = it }
                    engine.recognizeLine(
                        call.argument("path")!!,
                        call.argument("left")!!,
                        call.argument("top")!!,
                        call.argument("right")!!,
                        call.argument("bottom")!!,
                    )
                }
                "release" -> inBackground(result) {
                    handwriting?.close()
                    handwriting = null
                    null
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        worker.execute {
            handwriting?.close()
            handwriting = null
        }
        worker.shutdown()
        super.onDestroy()
    }

    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try {
                val value = work().takeUnless { it is Unit }
                mainThread.post { result.success(value) }
            } catch (e: Throwable) {
                // Throwable, not Exception: a missing or unloadable native
                // library is an Error, and must not take the app down.
                mainThread.post { result.error("FAILED", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    // ---- Document scanner ----

    private fun startScan(pageLimit: Int, result: MethodChannel.Result) {
        if (pendingScan != null) {
            result.error("BUSY", "The scanner is already open.", null)
            return
        }
        pendingScan = result
        val options = GmsDocumentScannerOptions.Builder()
            .setGalleryImportAllowed(true)
            .setPageLimit(pageLimit)
            .setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_JPEG)
            .setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL)
            .build()
        GmsDocumentScanning.getClient(options).getStartScanIntent(this)
            .addOnSuccessListener { sender ->
                try {
                    startIntentSenderForResult(sender, SCAN_REQUEST, null, 0, 0, 0)
                } catch (e: Exception) {
                    failScan(e)
                }
            }
            .addOnFailureListener(::failScan)
    }

    private fun failScan(e: Exception) {
        val message = when ((e as? MlKitException)?.errorCode) {
            MlKitException.UNSUPPORTED -> "This phone doesn't support Google's document scanner."
            MlKitException.UNAVAILABLE ->
                "Google Play services is still preparing the scanner. Connect to the internet and try again in a minute."
            else -> "The scanner couldn't open. ${e.message ?: ""}".trim()
        }
        pendingScan?.error("SCANNER", message, null)
        pendingScan = null
    }

    // ---- Export folder (Storage Access Framework) ----

    private fun pickFolder(result: MethodChannel.Result) {
        if (pendingFolder != null) {
            result.error("BUSY", "The folder chooser is already open.", null)
            return
        }
        pendingFolder = result
        try {
            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), FOLDER_REQUEST)
        } catch (e: ActivityNotFoundException) {
            pendingFolder = null
            result.error("FAILED", "This phone has no folder chooser.", null)
        }
    }

    private fun folder(uri: String?): DocumentFile? =
        uri?.let { DocumentFile.fromTreeUri(this, Uri.parse(it)) }?.takeIf { it.canWrite() }

    private fun writeFile(call: MethodCall) {
        val folder = folder(call.argument("treeUri"))
            ?: throw IOException("The export folder is no longer available. Choose it again in Settings.")
        // createFile never overwrites: it appends "(1)" when the name is taken.
        val target = folder.createFile(call.argument("mimeType")!!, call.argument("fileName")!!)
            ?: throw IOException("Android refused to create the file.")
        try {
            val out = contentResolver.openOutputStream(target.uri) ?: throw IOException("The file couldn't be opened.")
            out.use { File(call.argument<String>("sourcePath")!!).inputStream().use { input -> input.copyTo(it) } }
        } catch (e: Exception) {
            target.delete()
            throw e
        }
    }

    // ---- Contacts ----

    private fun addContact(call: MethodCall, result: MethodChannel.Result) {
        val intent = Intent(ContactsContract.Intents.Insert.ACTION).apply {
            type = ContactsContract.RawContacts.CONTENT_TYPE
            putExtra(ContactsContract.Intents.Insert.NAME, call.argument<String>("name"))
            putExtra(ContactsContract.Intents.Insert.COMPANY, call.argument<String>("company"))
            putExtra(ContactsContract.Intents.Insert.PHONE, call.argument<String>("phone"))
            putExtra(ContactsContract.Intents.Insert.EMAIL, call.argument<String>("email"))
        }
        try {
            startActivity(intent)
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("FAILED", "This phone has no contacts app.", null)
        }
    }

    // ---- Results ----

    @Deprecated("FlutterActivity is not a ComponentActivity, so the newer result API is unavailable.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val ok = resultCode == Activity.RESULT_OK
        when (requestCode) {
            SCAN_REQUEST -> {
                val pages = if (ok) GmsDocumentScanningResult.fromActivityResultIntent(data)?.pages else null
                pendingScan?.success(pages.orEmpty().map { it.imageUri.toString() })
                pendingScan = null
            }
            FOLDER_REQUEST -> {
                val uri = data?.data.takeIf { ok }
                if (uri != null) {
                    contentResolver.takePersistableUriPermission(
                        uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                    )
                }
                pendingFolder?.success(uri?.toString())
                pendingFolder = null
            }
        }
    }

    private companion object {
        const val SCAN_REQUEST = 7391
        const val FOLDER_REQUEST = 7392
    }
}
