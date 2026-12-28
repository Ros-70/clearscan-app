package com.skeptonic.clearscan

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract
import androidx.documentfile.provider.DocumentFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** Native features Flutter has no suitable plugin for, one channel each. */
class MainActivity : FlutterActivity() {
    private var pendingImages: MethodChannel.Result? = null
    private var pendingFolder: MethodChannel.Result? = null

    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainThread = Handler(Looper.getMainLooper())
    private var handwriting: HandwritingRecognizer? = null
    private var pages: PageScanner? = null
    private var scannerCamera: ScannerCamera? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        fun channel(name: String, handler: MethodChannel.MethodCallHandler) =
            MethodChannel(messenger, "com.skeptonic.clearscan/$name").setMethodCallHandler(handler)

        val scannerCamera = ScannerCamera(this, flutterEngine.renderer).also { scannerCamera = it }
        channel("scanner", scannerCamera)
        EventChannel(messenger, "com.skeptonic.clearscan/scanner_events").setStreamHandler(scannerCamera)
        channel("pages") { call, result ->
            when (call.method) {
                "scan" -> inBackground(result) { pageScanner().scan(call.argument("photo")!!) }
                "crop" -> inBackground(result) { pageScanner().crop(call.argument("photo")!!, call.argument("corners")!!) }
                "pickImages" -> pickImages(result)
                else -> result.notImplemented()
            }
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

    private fun pageScanner() = pages ?: PageScanner(applicationContext).also { pages = it }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        scannerCamera?.onPermissionResult(requestCode, grantResults)
    }

    override fun onDestroy() {
        scannerCamera?.close()
        worker.execute {
            pages?.close()
            pages = null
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

    // ---- Pictures already on the phone ----

    private fun pickImages(result: MethodChannel.Result) {
        if (pendingImages != null) {
            result.error("BUSY", "The picture chooser is already open.", null)
            return
        }
        pendingImages = result
        val intent = Intent(Intent.ACTION_GET_CONTENT)
            .setType("image/*")
            .addCategory(Intent.CATEGORY_OPENABLE)
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        try {
            startActivityForResult(intent, IMAGES_REQUEST)
        } catch (e: ActivityNotFoundException) {
            pendingImages = null
            result.error("FAILED", "This phone has no picture chooser.", null)
        }
    }

    private fun copyToCache(uris: List<Uri>): List<String> = uris.map { uri ->
        val file = File.createTempFile("import", ".jpg", cacheDir)
        val input = contentResolver.openInputStream(uri) ?: throw IOException("That picture couldn't be opened.")
        input.use { from -> file.outputStream().use { from.copyTo(it) } }
        file.path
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
            IMAGES_REQUEST -> {
                val result = pendingImages ?: return
                pendingImages = null
                val several = data?.clipData
                val uris = when {
                    !ok || data == null -> emptyList()
                    several != null -> List(several.itemCount) { several.getItemAt(it).uri }
                    else -> listOfNotNull(data.data)
                }
                inBackground(result) { copyToCache(uris) }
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
        const val IMAGES_REQUEST = 7391
        const val FOLDER_REQUEST = 7392
    }
}
