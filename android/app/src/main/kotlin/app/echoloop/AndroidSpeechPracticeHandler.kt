package app.echoloop

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File

/**
 * Android 语音练习平台桥接。
 *
 * 通过 MethodChannel/EventChannel 与 Dart 侧通信，
 * 使用 AudioRecord（WAV 录音）实现
 * 与 iOS 侧 IOSSpeechPracticeHandler 相同的协议。
 *
 * 语音识别由云端服务负责，
 * 原生层仅负责采集和文件操作。
 */
class AndroidSpeechPracticeHandler(
    private val activity: Activity,
    binaryMessenger: io.flutter.plugin.common.BinaryMessenger,
) : MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    PluginRegistry.RequestPermissionsResultListener {

    private val methodChannel = MethodChannel(binaryMessenger, "top.echo-loop/speech_practice")
    private val eventChannel = EventChannel(binaryMessenger, "top.echo-loop/speech_practice/events")
    private val mainHandler = Handler(Looper.getMainLooper())

    private var eventSink: EventChannel.EventSink? = null

    // 引擎级资源（warmup 创建，shutdown 释放）
    private val wavRecorder = WavRecorder()
    private var isEngineReady = false

    // 句子级状态
    private var isRecording = false
    @Volatile private var streamAudioEnabled = false
    private var currentPromptId: String? = null
    private var currentFilePath: String? = null
    private var finalTranscriptEmitted = false

    // 权限请求回调
    private var pendingPermissionResult: MethodChannel.Result? = null

    companion object {
        private const val TAG = "SpeechPractice"
        private const val PERMISSION_REQUEST_CODE = 9001
    }

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    // region StreamHandler

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    // endregion

    // region MethodCallHandler

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPermissionStatus" -> result.success(permissionMap())
            "requestPermissions" -> requestPermissions(result)
            "warmup" -> warmup(result)
            "startSession" -> startSession(call, result)
            "stopSession" -> stopSession(result)
            "trimRecording" -> {
                val path = call.argument<String>("filePath")
                val start = call.argument<Int>("startMs")
                val end = call.argument<Int>("endMs")
                val input = call.argument<Int>("inputMs")
                if (isRecording || path == null || path != currentFilePath ||
                    start == null || end == null || input == null) {
                    result.error("invalidArguments", "录音已切换或裁剪参数缺失", null)
                    return
                }
                try {
                    result.success(mapOf("diagnostics" to wavRecorder.trimRecording(path, start, end, input)))
                } catch (error: java.io.IOException) {
                    result.error("trimFailed", "写入裁剪录音失败", null)
                }
            }
            "cancelSession" -> cancelSession(result)
            "shutdown" -> shutdown(result)
            "deleteRecording" -> deleteRecording(call, result)
            "getDeviceInfo" -> {
                val runtime = Runtime.getRuntime()
                val memInfo = android.app.ActivityManager.MemoryInfo()
                (activity.getSystemService(android.content.Context.ACTIVITY_SERVICE) as android.app.ActivityManager)
                    .getMemoryInfo(memInfo)
                result.success(mapOf("ramBytes" to memInfo.totalMem))
            }
            else -> result.notImplemented()
        }
    }

    // endregion

    // region 权限

    private fun permissionMap(): Map<String, String> {
        val status = microphonePermissionStatus()
        // Android 只有 RECORD_AUDIO 一个权限，两个字段返回相同值。
        return mapOf("microphoneStatus" to status, "speechStatus" to status)
    }

    private fun microphonePermissionStatus(): String {
        return when {
            ContextCompat.checkSelfPermission(activity, Manifest.permission.RECORD_AUDIO)
                == PackageManager.PERMISSION_GRANTED -> "granted"
            ActivityCompat.shouldShowRequestPermissionRationale(
                activity, Manifest.permission.RECORD_AUDIO
            ) -> "denied"
            else -> "notDetermined"
        }
    }

    private fun requestPermissions(result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.RECORD_AUDIO)
            == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(permissionMap())
            return
        }
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.RECORD_AUDIO),
            PERMISSION_REQUEST_CODE,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray,
    ): Boolean {
        if (requestCode != PERMISSION_REQUEST_CODE) return false
        pendingPermissionResult?.success(permissionMap())
        pendingPermissionResult = null
        return true
    }

    // endregion

    // region warmup / shutdown

    private fun warmup(result: MethodChannel.Result) {
        if (isEngineReady) {
            result.success(emptyMap<String, Any>())
            return
        }

        // AudioRecord 需要权限，若未授予则延迟到 startSession 再初始化。
        if (microphonePermissionStatus() == "granted") {
            initWavRecorder()
        }

        isEngineReady = true
        result.success(emptyMap<String, Any>())
    }

    private fun shutdown(result: MethodChannel.Result) {
        isRecording = false
        cleanupSentenceState()
        cleanupEngine()
        result.success(emptyMap<String, Any>())
    }

    private fun initWavRecorder() {
        if (!wavRecorder.isInitialized) {
            val ok = wavRecorder.initialize()
            if (!ok) Log.w(TAG, "WavRecorder initialization failed")
        }
        // release() 会清空 onPcmChunk，重新初始化后必须恢复。
        wavRecorder.onPcmChunk = { pcm ->
            val promptId = currentPromptId
            if (streamAudioEnabled && promptId != null) {
                emitEvent(mapOf(
                    "type" to "realtimeAudioChunk",
                    "promptId" to promptId,
                    "audioChunk" to pcm,
                ))
            }
        }
    }

    private fun cleanupEngine() {
        wavRecorder.release()
        isEngineReady = false
        isRecording = false
    }

    // endregion

    // region startSession / stopSession / cancelSession

    private fun startSession(call: MethodCall, result: MethodChannel.Result) {
        streamAudioEnabled = call.argument<Boolean>("streamAudio") == true
        val promptId = call.argument<String>("promptId")
        if (promptId.isNullOrEmpty()) {
            result.error("invalidArguments", "Missing promptId", null)
            return
        }
        val locale = call.argument<String>("locale") ?: "en-US"

        if (!isEngineReady) {
            warmup(object : MethodChannel.Result {
                override fun success(r: Any?) {
                    doStartSession(promptId, result)
                }
                override fun error(code: String, msg: String?, details: Any?) {
                    result.error(code, msg, details)
                }
                override fun notImplemented() {}
            })
            return
        }

        doStartSession(promptId, result)
    }

    private fun doStartSession(promptId: String, result: MethodChannel.Result) {
        wavRecorder.resetCaptureDiagnostics()
        cleanupSentenceState()
        resetSentenceState(promptId)

        val fileName = sanitizeFileName(promptId)
        val file = File(activity.cacheDir, "$fileName-${System.currentTimeMillis()}.wav")
        currentFilePath = file.absolutePath

        // 延迟初始化 AudioRecord（权限可能在 warmup 之后才授予）。
        if (!wavRecorder.isInitialized) initWavRecorder()
        if (wavRecorder.isInitialized) {
            wavRecorder.startRecording(file.absolutePath)
        }

        isRecording = true
        result.success(mapOf("filePath" to file.absolutePath))
    }

    private fun stopSession(result: MethodChannel.Result) {
        isRecording = false
        streamAudioEnabled = false
        val promptId = currentPromptId ?: ""

        val filePath = if (wavRecorder.isInitialized) {
            wavRecorder.stopRecording()
        } else {
            currentFilePath
        }

        // 确保 Dart 侧总能收到 finalTranscriptReady，避免等超时。
        if (!finalTranscriptEmitted) {
            finalTranscriptEmitted = true
            emitEvent(mapOf(
                "type" to "finalTranscriptReady",
                "promptId" to promptId,
                "transcript" to "",
            ))
        }

        result.success(
            mapOf(
                "filePath" to (filePath ?: ""),
                "diagnostics" to wavRecorder.captureDiagnostics(),
            ),
        )
    }

    private fun cancelSession(result: MethodChannel.Result) {
        isRecording = false
        streamAudioEnabled = false
        cleanupSentenceState()
        result.success(emptyMap<String, Any>())
    }

    // endregion

    // region deleteRecording

    private fun deleteRecording(call: MethodCall, result: MethodChannel.Result) {
        val filePath = call.argument<String>("filePath")
        if (!filePath.isNullOrEmpty()) {
            try { File(filePath).delete() } catch (_: Exception) {}
        }
        if (currentFilePath == filePath) {
            currentFilePath = null
        }
        result.success(emptyMap<String, Any>())
    }

    // endregion

    // region 内部工具

    private fun resetSentenceState(promptId: String) {
        currentPromptId = promptId
        currentFilePath = null
        finalTranscriptEmitted = false
    }

    private fun cleanupSentenceState() {
        if (wavRecorder.isInitialized) {
            try { wavRecorder.stopRecording() } catch (_: Exception) {}
        }
        currentPromptId = null
        finalTranscriptEmitted = false
    }

    private fun emitEvent(event: Map<String, Any>) {
        mainHandler.post { eventSink?.success(event) }
    }

    private fun sanitizeFileName(promptId: String): String {
        return promptId.replace(Regex("[^a-zA-Z0-9\\-_]"), "-")
    }

    // endregion

    /** 页面退出时由 MainActivity 调用。 */
    fun dispose() {
        isRecording = false
        cleanupSentenceState()
        cleanupEngine()
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }
}
