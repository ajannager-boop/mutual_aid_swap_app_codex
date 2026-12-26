package com.nagerlabs.mutualaid

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    // Pending chat-file pick (paylas/chat_files channel). The Dart
    // side validates size/type again; native checks exist so a huge
    // file is never read into memory just to be rejected.
    private var pendingPick: MethodChannel.Result? = null
    private var pendingMaxBytes: Long = 700_000L

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "paylas/local_notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> {
                        val id = call.argument<Int>("id") ?: 0
                        val title = call.argument<String>("title") ?: ""
                        val body = call.argument<String>("body") ?: ""
                        val at = call.argument<Long>("atMillis") ?: 0L
                        if (at > System.currentTimeMillis()) {
                            LocalAlarms.schedule(this, id, title, body, at)
                        }
                        result.success(null)
                    }
                    "cancel" -> {
                        LocalAlarms.cancel(this, call.argument<Int>("id") ?: 0)
                        result.success(null)
                    }
                    "requestPermission" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            ContextCompat.checkSelfPermission(
                                this, Manifest.permission.POST_NOTIFICATIONS
                            ) != PackageManager.PERMISSION_GRANTED
                        ) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                4101
                            )
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // Initial share-link intent (https://.../?listing=<id>),
        // read once by DeepLink.captureInitial() at startup.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "paylas/deep_link")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialLink" -> result.success(intent?.data?.toString())
                    else -> result.notImplemented()
                }
            }
        // Chat file attachments without a file_picker plugin:
        // ACTION_OPEN_DOCUMENT to pick, cache file + FileProvider
        // ACTION_VIEW (share-sheet fallback) to open.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "paylas/chat_files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFile" -> {
                        if (pendingPick != null) {
                            result.error("busy", "A file pick is already open", null)
                            return@setMethodCallHandler
                        }
                        pendingMaxBytes =
                            (call.argument<Number>("maxBytes")?.toLong()) ?: 700_000L
                        pendingPick = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, PICK_FILE_REQUEST)
                        } catch (e: ActivityNotFoundException) {
                            pendingPick = null
                            result.error("no_picker", "No document picker", null)
                        }
                    }
                    "openFile" -> {
                        val name = call.argument<String>("name") ?: "file"
                        val mime = call.argument<String>("mime")
                            ?: "application/octet-stream"
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) {
                            result.error("bad_args", "Missing bytes", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(openChatFile(name, mime, bytes))
                        } catch (e: Exception) {
                            result.error("open_failed", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun openChatFile(name: String, mime: String, bytes: ByteArray): String {
        val safeName = name.replace(Regex("[/\\\\]"), "_")
            .ifBlank { "file" }
        val dir = File(cacheDir, "chat_files").apply { mkdirs() }
        val file = File(dir, safeName)
        file.writeBytes(bytes)
        val uri = FileProvider.getUriForFile(
            this, "$packageName.fileprovider", file
        )
        val view = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return try {
            startActivity(view)
            "opened"
        } catch (e: ActivityNotFoundException) {
            // No viewer for this type: share sheet lets the user
            // save it to Drive/Files or send it elsewhere.
            val send = Intent(Intent.ACTION_SEND).apply {
                type = mime
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(send, safeName))
            "shared"
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_FILE_REQUEST) return
        val result = pendingPick ?: return
        pendingPick = null
        val uri: Uri? = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null) // user cancelled
            return
        }
        Thread {
            try {
                var displayName = "file"
                var size = -1L
                contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val nameIdx =
                            cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (nameIdx >= 0) {
                            displayName = cursor.getString(nameIdx) ?: displayName
                        }
                        val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                        if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                            size = cursor.getLong(sizeIdx)
                        }
                    }
                }
                if (size > pendingMaxBytes) {
                    runOnUiThread {
                        result.error("too_large", "File exceeds size cap", null)
                    }
                    return@Thread
                }
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    // Read at most cap+1 bytes so an unreported huge
                    // file cannot exhaust memory.
                    val limit = (pendingMaxBytes + 1).toInt()
                    val buffer = ByteArray(limit)
                    var offset = 0
                    while (offset < limit) {
                        val read = input.read(buffer, offset, limit - offset)
                        if (read < 0) break
                        offset += read
                    }
                    buffer.copyOf(offset)
                } ?: ByteArray(0)
                if (bytes.size > pendingMaxBytes) {
                    runOnUiThread {
                        result.error("too_large", "File exceeds size cap", null)
                    }
                    return@Thread
                }
                runOnUiThread {
                    result.success(
                        mapOf("name" to displayName, "bytes" to bytes)
                    )
                }
            } catch (e: Exception) {
                runOnUiThread { result.error("pick_failed", e.message, null) }
            }
        }.start()
    }

    companion object {
        private const val PICK_FILE_REQUEST = 4202
    }
}
