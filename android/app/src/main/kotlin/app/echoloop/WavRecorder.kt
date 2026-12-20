package app.echoloop

import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.SystemClock
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.max
import kotlin.math.min

/**
 * AudioRecord + WAV 文件录制模块。
 *
 * 职责：管理 AudioRecord 生命周期、将 PCM 数据写入 WAV 文件并交付实时音频。
 */
class WavRecorder {

    var onPcmChunk: ((ByteArray) -> Unit)? = null

    private var audioRecord: AudioRecord? = null
    private var recordingJob: Job? = null
    private var wavFile: RandomAccessFile? = null
    private var currentFilePath: String? = null
    @Volatile private var totalDataBytes: Int = 0
    private val positiveReadFrames = AtomicLong(0)
    private val zeroReadCount = AtomicLong(0)
    private val errorReadCount = AtomicLong(0)
    @Volatile private var lastNonPositiveReadResult: Int? = null
    @Volatile private var recordingStartElapsedMs: Long? = null
    @Volatile private var recordingStartState: Int? = null
    @Volatile private var recordingStartAttempted = false
    @Volatile private var recordingStarted = false
    @Volatile private var stopJoinTimedOut = false

    /** 是否已初始化 AudioRecord。 */
    val isInitialized: Boolean get() = audioRecord != null

    companion object {
        private const val TAG = "WavRecorder"
        private const val SAMPLE_RATE = 16000
        private const val CHANNEL_CONFIG = AudioFormat.CHANNEL_IN_MONO
        private const val AUDIO_FORMAT = AudioFormat.ENCODING_PCM_16BIT
        private const val BUFFER_SIZE_FRAMES = 1024
        private const val GAIN = 2.2f
        private const val BYTES_PER_SAMPLE = 2
        private const val NUM_CHANNELS = 1

        private const val WAV_HEADER_SIZE = 44
    }

    /**
     * 初始化 AudioRecord 实例。不开始录音。
     * @return true 表示初始化成功。
     */
    fun initialize(): Boolean {
        val minBufferSize = AudioRecord.getMinBufferSize(SAMPLE_RATE, CHANNEL_CONFIG, AUDIO_FORMAT)
        if (minBufferSize == AudioRecord.ERROR || minBufferSize == AudioRecord.ERROR_BAD_VALUE) {
            Log.e(TAG, "AudioRecord.getMinBufferSize failed: $minBufferSize")
            return false
        }
        val bufferSize = max(minBufferSize, BUFFER_SIZE_FRAMES * BYTES_PER_SAMPLE)
        return try {
            val recorder = AudioRecord(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                SAMPLE_RATE,
                CHANNEL_CONFIG,
                AUDIO_FORMAT,
                bufferSize,
            )
            if (recorder.state != AudioRecord.STATE_INITIALIZED) {
                Log.e(TAG, "AudioRecord failed to initialize, state=${recorder.state}")
                recorder.release()
                return false
            }
            audioRecord = recorder
            true
        } catch (e: SecurityException) {
            Log.e(TAG, "RECORD_AUDIO permission not granted", e)
            false
        } catch (e: Exception) {
            Log.e(TAG, "AudioRecord init failed", e)
            false
        }
    }

    /**
     * 开始录音并写入 WAV 文件。
     * @param filePath WAV 输出路径。
     */
    fun startRecording(filePath: String) {
        recordingStartAttempted = true
        val recorder = audioRecord ?: return
        currentFilePath = filePath
        totalDataBytes = 0

        val raf = RandomAccessFile(File(filePath), "rw")
        writeWavHeader(raf)
        wavFile = raf

        recorder.startRecording()
        recordingStarted = true
        recordingStartState = recorder.recordingState
        recordingStartElapsedMs = SystemClock.elapsedRealtime()

        recordingJob = CoroutineScope(Dispatchers.IO).launch {
            val buffer = ShortArray(BUFFER_SIZE_FRAMES)
            while (isActive) {
                val read = recorder.read(buffer, 0, buffer.size)
                if (read == 0) {
                    zeroReadCount.incrementAndGet()
                    lastNonPositiveReadResult = read
                    continue
                }
                if (read < 0) {
                    errorReadCount.incrementAndGet()
                    lastNonPositiveReadResult = read
                    continue
                }
                positiveReadFrames.addAndGet(read.toLong())
                val output = wavFile ?: break
                try {
                    writePcmChunk(output, buffer, read)
                } catch (error: IOException) {
                    Log.e(TAG, "写入录音失败", error)
                }
            }
        }
    }

    /**
     * 停止录音，回填 WAV 头中的文件大小。
     * @return 录音文件路径。
     */
    fun stopRecording(): String? {
        // 先等录音协程真正退出，再操作 AudioRecord 和文件，避免 read() 与 stop() 并发。
        // 录音中 read() 最多阻塞一个 buffer 周期（~64ms）必然返回，join 不会卡死；
        // withTimeoutOrNull 兜底：极端情况（麦克风 hang）超时后退回原 stop() 行为，不劣于现状。
        val job = recordingJob
        val recordingJobJoined = runBlocking {
            if (job == null) {
                true
            } else {
                withTimeoutOrNull(500) {
                    job.cancelAndJoin()
                    true
                } ?: false
            }
        }
        stopJoinTimedOut = !recordingJobJoined
        recordingJob = null

        try {
            audioRecord?.stop()
        } catch (e: IllegalStateException) {
            Log.w(TAG, "AudioRecord.stop() failed", e)
        }

        patchWavHeader()
        wavFile?.close()
        wavFile = null

        return currentFilePath
    }

    /** 返回本轮采集统计，不包含录音内容。 */
    fun captureDiagnostics(): String {
        val readFrames = positiveReadFrames.get()
        val writtenBytes = totalDataBytes.toLong()
        val elapsedMs = recordingStartElapsedMs?.let {
            (SystemClock.elapsedRealtime() - it).coerceAtLeast(0L)
        }
        val writtenDurationMs =
            (writtenBytes / BYTES_PER_SAMPLE * 1000L) / SAMPLE_RATE

        return "audioRecordInitialized=${isInitialized} " +
            "startAttempted=$recordingStartAttempted " +
            "startSucceeded=$recordingStarted " +
            "recordingStateAtStart=${recordingStartState ?: "unknown"} " +
            "stopJoinTimedOut=$stopJoinTimedOut " +
            "positiveReadFrames=$readFrames " +
            "zeroReadCount=${zeroReadCount.get()} " +
            "errorReadCount=${errorReadCount.get()} " +
            "lastNonPositiveRead=$lastNonPositiveReadResult " +
            "streamGain=1.0 fileGain=$GAIN " +
            "writtenDataBytes=$writtenBytes " +
            "writtenDurationMs=$writtenDurationMs " +
            "captureElapsedMs=${elapsedMs ?: -1}"
    }

    /** 新会话开始时清空上轮统计，即使本轮 AudioRecord 初始化失败也不会复用旧数据。 */
    fun resetCaptureDiagnostics() {
        totalDataBytes = 0
        positiveReadFrames.set(0)
        zeroReadCount.set(0)
        errorReadCount.set(0)
        lastNonPositiveReadResult = null
        recordingStartElapsedMs = null
        recordingStartState = null
        recordingStartAttempted = false
        recordingStarted = false
        stopJoinTimedOut = false
    }

    /** 释放 AudioRecord 和所有资源。 */
    fun release() {
        // 同 stopRecording：先 join 录音协程，消除与 stop()/release() 的并发。
        runBlocking {
            withTimeoutOrNull(500) { recordingJob?.cancelAndJoin() }
        }
        recordingJob = null

        try {
            audioRecord?.stop()
        } catch (_: IllegalStateException) {
            // 可能还没 start，忽略。
        }
        audioRecord?.release()
        audioRecord = null

        wavFile?.close()
        wavFile = null
        currentFilePath = null
        onPcmChunk = null
    }

    /** 实时检测和转录使用原始振幅，回放增益只应用于文件。 */
    internal fun writePcmChunk(output: RandomAccessFile, samples: ShortArray, count: Int) {
        val byteCount = count * BYTES_PER_SAMPLE
        val playback = ByteBuffer.allocate(byteCount).order(ByteOrder.LITTLE_ENDIAN)
        for (i in 0 until count) {
            val amplified = (samples[i] * GAIN).toInt()
            playback.putShort(amplified.coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt()).toShort())
        }
        output.write(playback.array())
        totalDataBytes += byteCount

        // AudioRecord 会复用 samples，异步事件必须持有独立的音频副本。
        val send = onPcmChunk ?: return
        val raw = ByteBuffer.allocate(byteCount).order(ByteOrder.LITTLE_ENDIAN)
        raw.asShortBuffer().put(samples, 0, count)
        send(raw.array())
    }

    /** 写 44 字节 RIFF/WAV 头（data size 用占位值）。 */
    private fun writeWavHeader(raf: RandomAccessFile) {
        val byteRate = SAMPLE_RATE * NUM_CHANNELS * BYTES_PER_SAMPLE
        val blockAlign = NUM_CHANNELS * BYTES_PER_SAMPLE

        raf.writeBytes("RIFF")
        raf.writeIntLE(0) // 文件总大小占位
        raf.writeBytes("WAVE")

        // fmt 子块
        raf.writeBytes("fmt ")
        raf.writeIntLE(16) // PCM fmt chunk size
        raf.writeShortLE(1) // PCM format
        raf.writeShortLE(NUM_CHANNELS)
        raf.writeIntLE(SAMPLE_RATE)
        raf.writeIntLE(byteRate)
        raf.writeShortLE(blockAlign)
        raf.writeShortLE(BYTES_PER_SAMPLE * 8)

        // data 子块
        raf.writeBytes("data")
        raf.writeIntLE(0) // data size 占位
    }

    /** 回填 WAV 头中的文件总大小和 data chunk 大小。 */
    private fun patchWavHeader() {
        val raf = wavFile ?: return
        try {
            // data chunk size at byte 40
            raf.seek(40)
            raf.writeIntLE(totalDataBytes)
            // RIFF chunk size at byte 4
            raf.seek(4)
            raf.writeIntLE(36 + totalDataBytes)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to patch WAV header", e)
        }
    }
    /** 只处理本录音器生成的单声道 PCM。流与文件偏差超过缓冲余量时保留原件。 */
    fun trimRecording(filePath: String, startMs: Int, endMs: Int, inputMs: Int): String {
        val source = File(filePath)
        val bytesPerMs = SAMPLE_RATE * BYTES_PER_SAMPLE / 1000L
        val audioBytes = source.length() - WAV_HEADER_SIZE
        val originalMs = audioBytes / bytesPerMs
        if (stopJoinTimedOut || startMs < 0 || endMs <= startMs || endMs > inputMs ||
            kotlin.math.abs(originalMs - inputMs) > 200 || audioBytes <= 0) {
            return "保留原录音：范围或时长异常 originalMs=$originalMs"
        }
        val start = startMs * bytesPerMs
        val end = if (endMs == inputMs) audioBytes else min(audioBytes, endMs * bytesPerMs)
        if (end <= start || end - start == audioBytes) return "保留原录音 originalMs=$originalMs"

        val temp = File.createTempFile("speech-", ".wav", source.parentFile)
        try {
            RandomAccessFile(source, "r").use { src ->
                RandomAccessFile(temp, "rw").use { dst ->
                    writeWavHeader(dst)
                    src.seek(WAV_HEADER_SIZE + start)
                    val buffer = ByteArray(16384)
                    var remaining = end - start
                    while (remaining > 0) {
                        val size = min(remaining, buffer.size.toLong()).toInt()
                        src.readFully(buffer, 0, size)
                        dst.write(buffer, 0, size)
                        remaining -= size
                    }
                    dst.seek(40)
                    dst.writeIntLE((end - start).toInt())
                    dst.seek(4)
                    dst.writeIntLE(36 + (end - start).toInt())
                }
            }
            if (!temp.renameTo(source)) throw java.io.IOException("替换录音失败")
            return "裁剪完成 originalMs=$originalMs outputMs=${(end - start) / bytesPerMs}"
        } finally {
            if (temp.exists() && !temp.delete()) Log.w(TAG, "裁剪临时文件清理失败")
        }
    }
}

/** 以 little-endian 写入 4 字节整数。 */
private fun RandomAccessFile.writeIntLE(value: Int) {
    write(value and 0xFF)
    write(value shr 8 and 0xFF)
    write(value shr 16 and 0xFF)
    write(value shr 24 and 0xFF)
}

/** 以 little-endian 写入 2 字节短整数。 */
private fun RandomAccessFile.writeShortLE(value: Int) {
    write(value and 0xFF)
    write(value shr 8 and 0xFF)
}
