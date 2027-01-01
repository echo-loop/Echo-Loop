package app.echoloop

import android.content.ContentValues
import android.content.Context
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

/**
 * 把 PNG 图片保存到相机目录（DCIM/Camera）。
 *
 * 部分系统图库的「照片」页只展示相机与截屏目录，写到 Pictures 下用户找不到。
 * Android 9 及以前需要调用方先取得存储写入权限。
 */
class AndroidPhotoSaver(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "top.echo-loop/photo_saver")
    private val mainHandler = Handler(Looper.getMainLooper())
    private val directory = "${Environment.DIRECTORY_DCIM}/Camera"

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "saveImage") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val bytes = requireNotNull(call.argument<ByteArray>("bytes"))
            val name = requireNotNull(call.argument<String>("name"))
            Thread {
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        saveToMediaStore(bytes, name)
                    } else {
                        saveToFile(bytes, name)
                    }
                    mainHandler.post { result.success(null) }
                } catch (e: Exception) {
                    // 通道边界：任何写入失败都要回传给 Dart，否则调用方会一直等待。
                    Log.w("PhotoSaver", "保存图片失败", e)
                    mainHandler.post { result.error("SAVE_FAILED", e.toString(), null) }
                }
            }.start()
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    private fun imageValues(fileName: String) = ContentValues().apply {
        put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
        put(MediaStore.Images.Media.MIME_TYPE, "image/png")
        // PNG 没有拍摄时间，不写入时部分图库不会排在当天。
        put(MediaStore.Images.Media.DATE_TAKEN, System.currentTimeMillis())
    }

    private fun saveToMediaStore(bytes: ByteArray, name: String) {
        val resolver = context.contentResolver
        val values = imageValues("$name.png").apply {
            put(MediaStore.Images.Media.RELATIVE_PATH, directory)
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val uri: Uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("媒体库插入失败")
        try {
            val stream = resolver.openOutputStream(uri) ?: throw IOException("无法写入媒体库")
            stream.use { it.write(bytes) }
            val published = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
            resolver.update(uri, published, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
    }

    @Suppress("DEPRECATION")
    private fun saveToFile(bytes: ByteArray, name: String) {
        val folder = File(Environment.getExternalStorageDirectory(), directory)
        if (!folder.isDirectory && !folder.mkdirs()) throw IOException("无法创建相机目录")
        val file = generateSequence(0) { it + 1 }
            .map { File(folder, if (it == 0) "$name.png" else "$name($it).png") }
            .first { !it.exists() }
        file.writeBytes(bytes)
        val values = imageValues(file.name).apply {
            put(MediaStore.Images.Media.DATA, file.absolutePath)
        }
        // 插入失败时退回系统扫描，保证图库能索引到已写入的文件。
        if (context.contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) == null) {
            MediaScannerConnection.scanFile(context, arrayOf(file.absolutePath), null, null)
        }
    }
}
