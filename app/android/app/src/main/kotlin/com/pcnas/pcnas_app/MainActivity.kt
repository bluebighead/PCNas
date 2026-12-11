package com.pcnas.pcnas_app

import android.content.ContentValues
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException

/**
 * 手机本地文件能力：
 * 1. 申请"所有文件访问权限"，供 App 内置本机文件浏览；
 * 2. 把下载的临时文件自动保存到公共 Download 目录（Android 10+ 走 MediaStore，无需权限）。
 */
class MainActivity : FlutterActivity() {
    private val channelName = "pcnas/fileio"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasStorageAccess" -> result.success(hasStorageAccess())
                    "requestStorageAccess" -> {
                        requestStorageAccess()
                        result.success(true)
                    }
                    "saveToDownloads" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val fileName = call.argument<String>("fileName")
                        if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                            result.error("bad_args", "缺少文件名或源路径", null)
                        } else {
                            try {
                                result.success(saveToDownloads(sourcePath, fileName))
                            } catch (e: Exception) {
                                result.error("save_failed", e.message ?: "保存失败", null)
                            }
                        }
                    }
                    "saveToDirectory" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val fileName = call.argument<String>("fileName")
                        val targetDir = call.argument<String>("targetDir")
                        if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank() ||
                            targetDir.isNullOrBlank()
                        ) {
                            result.error("bad_args", "缺少文件名、源路径或目标目录", null)
                        } else {
                            try {
                                result.success(saveToDirectory(sourcePath, fileName, targetDir))
                            } catch (e: Exception) {
                                result.error("save_failed", e.message ?: "保存失败", null)
                            }
                        }
                    }
                    "openLocalFile" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("bad_args", "缺少文件路径", null)
                        } else {
                            try {
                                openLocalFile(path)
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("open_failed", e.message ?: "打开失败", null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Android 11+ 需要"所有文件访问"；更早系统检查旧存储权限 */
    private fun hasStorageAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            checkSelfPermission(android.Manifest.permission.READ_EXTERNAL_STORAGE) ==
                android.content.pm.PackageManager.PERMISSION_GRANTED
        }
    }

    /** Android 11+ 跳转授权页；更早系统弹传统权限对话框 */
    private fun requestStorageAccess() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                        Uri.parse("package:$packageName")
                    )
                )
            } catch (e: Exception) {
                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
            }
        } else {
            requestPermissions(
                arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE),
                1001
            )
        }
    }

    /** 保存到公共 Download 目录，返回实际使用的文件名 */
    private fun saveToDownloads(sourcePath: String, fileName: String): String {
        val source = File(sourcePath)
        if (!source.exists()) throw IOException("临时文件不存在")
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            saveViaMediaStore(source, fileName)
        } else {
            saveLegacy(source, fileName)
        }
    }

    /** 保存到自定义目录（需要文件访问权限），返回实际使用的文件名 */
    private fun saveToDirectory(sourcePath: String, fileName: String, targetDir: String): String {
        val source = File(sourcePath)
        if (!source.exists()) throw IOException("临时文件不存在")
        val dir = File(targetDir)
        if (!dir.exists() && !dir.mkdirs()) throw IOException("无法创建保存目录")

        val base = fileName.substringBeforeLast('.', fileName)
        val ext = if (fileName.contains('.')) "." + fileName.substringAfterLast('.') else ""
        var target = File(dir, fileName)
        var index = 1
        while (target.exists() && index < 100) {
            target = File(dir, "$base ($index)$ext")
            index++
        }
        FileInputStream(source).use { input ->
            FileOutputStream(target).use { output -> input.copyTo(output) }
        }
        // 通知系统媒体库刷新，文件管理器/相册能及时看到
        MediaScannerConnection.scanFile(this, arrayOf(target.absolutePath), null, null)
        return target.name
    }

    /** 用系统应用打开文件；APK 直接进入安装器 */
    private fun openLocalFile(path: String) {
        val file = File(path)
        if (!file.exists()) throw IOException("文件不存在")
        // 通过 FileProvider 暴露文件，Android 7+ 不允许直接传 file://
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val mime = MimeTypeMap.getSingleton()
            .getMimeTypeFromExtension(file.extension.lowercase()) ?: "*/*"
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        if (mime == "application/vnd.android.package-archive") {
            startActivity(intent)
        } else {
            startActivity(Intent.createChooser(intent, "打开文件"))
        }
    }

    /** Android 10+：通过 MediaStore 写入 Download，同自动改名，无需存储权限 */
    private fun saveViaMediaStore(source: File, fileName: String): String {
        val resolver = contentResolver
        val uniqueName = buildUniqueName(fileName)
        val mime = MimeTypeMap.getSingleton()
            .getMimeTypeFromExtension(uniqueName.substringAfterLast('.', "").lowercase())
            ?: "application/octet-stream"

        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, uniqueName)
            put(MediaStore.Downloads.MIME_TYPE, mime)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val uri = resolver.insert(collection, values) ?: throw IOException("无法创建下载文件")
        try {
            resolver.openOutputStream(uri)?.use { output ->
                FileInputStream(source).use { input -> input.copyTo(output) }
            } ?: throw IOException("无法写入 Download 目录")
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        return uniqueName
    }

    /** 同名文件自动生成 name (1).ext */
    private fun buildUniqueName(fileName: String): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return fileName
        val base = fileName.substringBeforeLast('.', fileName)
        val ext = if (fileName.contains('.')) "." + fileName.substringAfterLast('.') else ""
        var candidate = fileName
        var index = 1
        while (index < 100 && downloadExists(candidate)) {
            candidate = "$base ($index)$ext"
            index++
        }
        return candidate
    }

    private fun downloadExists(name: String): Boolean {
        val selection = "${MediaStore.Downloads.DISPLAY_NAME} = ? AND " +
            "${MediaStore.Downloads.RELATIVE_PATH} LIKE ?"
        val args = arrayOf(name, "%${Environment.DIRECTORY_DOWNLOADS}%")
        contentResolver.query(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
            arrayOf(MediaStore.Downloads._ID),
            selection,
            args,
            null
        )?.use { cursor ->
            return cursor.count > 0
        }
        return false
    }

    /** Android 9 及以下：直接写入公共 Download 目录（需旧存储权限） */
    @Suppress("DEPRECATION")
    private fun saveLegacy(source: File, fileName: String): String {
        val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        if (!dir.exists() && !dir.mkdirs()) throw IOException("无法创建 Download 目录")

        val base = fileName.substringBeforeLast('.', fileName)
        val ext = if (fileName.contains('.')) "." + fileName.substringAfterLast('.') else ""
        var target = File(dir, fileName)
        var index = 1
        while (target.exists() && index < 100) {
            target = File(dir, "$base ($index)$ext")
            index++
        }
        FileInputStream(source).use { input ->
            FileOutputStream(target).use { output -> input.copyTo(output) }
        }
        return target.name
    }
}
