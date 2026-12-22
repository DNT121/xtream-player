package com.local.xtream.xtream_player

import android.Manifest
import android.app.DownloadManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.DocumentsContract
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "xtream_player/android_platform"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestNotificationPermissionIfNeeded()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isEmulator" -> result.success(detectEmulator())
                    "startDownloadService" -> {
                        val title = call.argument<String>("title") ?: "Downloading..."
                        val detail = call.argument<String>("detail") ?: "Starting download"
                        val progress = call.argument<Int>("progress") ?: -1
                        sendServiceIntent(DownloadForegroundService.ACTION_START, title, detail, progress)
                        result.success(true)
                    }
                    "updateDownloadService" -> {
                        val title = call.argument<String>("title") ?: "Downloading..."
                        val detail = call.argument<String>("detail") ?: ""
                        val progress = call.argument<Int>("progress") ?: -1
                        sendServiceIntent(DownloadForegroundService.ACTION_UPDATE, title, detail, progress)
                        result.success(true)
                    }
                    "stopDownloadService" -> {
                        val intent = Intent(this, DownloadForegroundService::class.java).apply {
                            action = DownloadForegroundService.ACTION_STOP
                        }
                        try {
                            startService(intent)
                        } catch (_: Exception) {}
                        result.success(true)
                    }
                    "openFolder" -> {
                        val rawPath = call.argument<String>("path") ?: ""
                        result.success(openFolderInFileManager(rawPath))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun sendServiceIntent(action: String, title: String, detail: String, progress: Int) {
        val intent = Intent(this, DownloadForegroundService::class.java).apply {
            this.action = action
            putExtra(DownloadForegroundService.EXTRA_TITLE, title)
            putExtra(DownloadForegroundService.EXTRA_DETAIL, detail)
            putExtra(DownloadForegroundService.EXTRA_PROGRESS, progress)
        }
        try {
            if (action == DownloadForegroundService.ACTION_START && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                ContextCompat.startForegroundService(this, intent)
            } else {
                startService(intent)
            }
        } catch (_: Exception) {}
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    1001,
                )
            }
        }
    }

    private fun openFolderInFileManager(rawPath: String): Boolean {
        val target = File(rawPath)
        val folder = if (target.isDirectory) target else (target.parentFile ?: target)
        val extRoot = Environment.getExternalStorageDirectory().absolutePath
        val folderAbs = folder.absolutePath

        // Compute relative path under /storage/emulated/0 if possible
        val relPath = if (folderAbs.startsWith(extRoot)) {
            folderAbs.removePrefix(extRoot).trimStart('/')
        } else {
            null
        }

        // 1. Best experience on Android Files / DocumentsUI: open directly inside folder
        if (relPath != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            try {
                val docUri = DocumentsContract.buildDocumentUri(
                    "com.android.externalstorage.documents",
                    "primary:$relPath",
                )
                val intent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(docUri, DocumentsContract.Document.MIME_TYPE_DIR)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                startActivity(intent)
                return true
            } catch (_: Exception) {}

            // 2. Fallback: resource/folder intent supported by third-party file managers
            try {
                val uri = Uri.parse("content://com.android.externalstorage.documents/document/primary%3A${Uri.encode(relPath)}")
                val intent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "resource/folder")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
                return true
            } catch (_: Exception) {}

            // 3. Fallback: open document tree picker rooted at that directory
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                try {
                    val treeUri = DocumentsContract.buildDocumentUri(
                        "com.android.externalstorage.documents",
                        "primary:$relPath",
                    )
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                        putExtra(DocumentsContract.EXTRA_INITIAL_URI, treeUri)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    return true
                } catch (_: Exception) {}
            }
        }

        // 4. Universal fallback: open system Downloads / Files UI
        return try {
            val intent = Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun detectEmulator(): Boolean {
        val fp = Build.FINGERPRINT.lowercase()
        val model = Build.MODEL.lowercase()
        val hw = Build.HARDWARE.lowercase()
        val prod = Build.PRODUCT.lowercase()
        return fp.contains("generic") ||
            fp.contains("emu") ||
            model.contains("emulator") ||
            model.contains("sdk_gphone") ||
            model.contains("android sdk built for") ||
            hw.contains("goldfish") ||
            hw.contains("ranchu") ||
            prod.contains("sdk_gphone") ||
            prod.contains("vbox")
    }
}
