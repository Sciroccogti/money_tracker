package com.sciroccogti.money_tracker

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.sciroccogti.money_tracker/files"
        private const val REQUEST_PICK_BACKUP = 4107
        private const val MAX_BACKUP_BYTES = 20 * 1024 * 1024
        private const val SHARE_DIR = "share"
    }

    private var pendingPickResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "shareFile" -> {
                        try {
                            val fileName = call.argument<String>("fileName")
                                ?: "money_tracker_export.json"
                            val content = call.argument<String>("content") ?: ""
                            val mimeType = call.argument<String>("mimeType")
                                ?: "application/octet-stream"
                            val chooserTitle = call.argument<String>("chooserTitle")
                                ?: "分享"
                            shareContent(fileName, content, mimeType, chooserTitle)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SHARE_FAILED", e.message ?: "分享失败", null)
                        }
                    }
                    "pickBackupFile" -> pickBackupFile(result)
                    else -> result.notImplemented()
                }
            }
    }

    /** 把文本写到 cache/share/ 后通过系统分享面板发出去（接收方拿到临时读权限）。 */
    private fun shareContent(
        fileName: String,
        content: String,
        mimeType: String,
        chooserTitle: String
    ) {
        val safeName = File(fileName).name.ifBlank { "money_tracker_export.json" }
        val dir = File(cacheDir, SHARE_DIR)
        if (!dir.exists()) {
            dir.mkdirs()
        }
        val file = File(dir, safeName)
        file.writeText(content, Charsets.UTF_8)

        val uri: Uri = FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            file
        )
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = mimeType
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newUri(contentResolver, safeName, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(intent, chooserTitle)
        chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        startActivity(chooser)
    }

    /** 用系统文件选择器（SAF）选一份 JSON 备份，读成字符串返回给 Dart。 */
    private fun pickBackupFile(result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            result.error("BUSY", "已经有一个文件选择框正在打开", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("application/json", "text/plain", "application/octet-stream")
            )
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        pendingPickResult = result
        try {
            startActivityForResult(intent, REQUEST_PICK_BACKUP)
        } catch (e: Exception) {
            pendingPickResult = null
            result.error("PICK_FAILED", e.message ?: "无法打开文件选择器", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_PICK_BACKUP) {
            return
        }
        val result = pendingPickResult ?: return
        pendingPickResult = null
        if (resultCode != Activity.RESULT_OK) {
            result.success(null)
            return
        }
        val uri: Uri = data?.data ?: run {
            result.success(null)
            return
        }
        try {
            result.success(
                mapOf(
                    "name" to displayName(uri),
                    "content" to readLimited(uri)
                )
            )
        } catch (e: Exception) {
            result.error("READ_FAILED", e.message ?: "读取备份文件失败", null)
        }
    }

    private fun displayName(uri: Uri): String {
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val value = cursor.getString(0)
                    if (!value.isNullOrBlank()) {
                        return value
                    }
                }
            }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment ?: "备份文件"
    }

    private fun readLimited(uri: Uri): String {
        val output = ByteArrayOutputStream()
        val input = contentResolver.openInputStream(uri)
            ?: throw IOException("无法打开所选文件")
        input.use { stream ->
            val buffer = ByteArray(8192)
            var total = 0
            while (true) {
                val read = stream.read(buffer)
                if (read < 0) break
                total += read
                if (total > MAX_BACKUP_BYTES) {
                    throw IOException("文件超过 20 MB，无法作为账本备份导入")
                }
                output.write(buffer, 0, read)
            }
        }
        return String(output.toByteArray(), Charsets.UTF_8)
    }
}
