package app.echoloop

import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import kotlin.math.sin
import java.io.File
import java.io.RandomAccessFile
import java.nio.file.Files

class WavRecorderTrimTest {

    private lateinit var tempDir: File
    private val recorder = WavRecorder()

    companion object {
        private const val SAMPLE_RATE = 16000
        private const val BYTES_PER_SAMPLE = 2
        private const val WAV_HEADER_SIZE = 44

        /** 生成指定时长（毫秒）的静音采样。 */
        fun silenceSamples(durationMs: Int): ShortArray {
            val frames = (SAMPLE_RATE * durationMs) / 1000
            return ShortArray(frames) { 0 }
        }

        /**
         * 生成指定时长（毫秒）的正弦波采样。
         */
        fun speechSamples(durationMs: Int, amplitude: Short = 3000): ShortArray {
            val frames = (SAMPLE_RATE * durationMs) / 1000
            val freq = 440.0 // Hz
            return ShortArray(frames) { i ->
                val t = i.toDouble() / SAMPLE_RATE
                (amplitude * sin(2 * Math.PI * freq * t)).toInt().toShort()
            }
        }

        /** 将采样数组拼接。 */
        fun concat(vararg arrays: ShortArray): ShortArray {
            val total = arrays.sumOf { it.size }
            val result = ShortArray(total)
            var offset = 0
            for (arr in arrays) {
                arr.copyInto(result, offset)
                offset += arr.size
            }
            return result
        }

        /** 将采样数据写为合法 WAV 文件。 */
        fun writeWav(file: File, samples: ShortArray) {
            RandomAccessFile(file, "rw").use { raf ->
                val dataSize = samples.size * BYTES_PER_SAMPLE
                val byteRate = SAMPLE_RATE * BYTES_PER_SAMPLE
                // RIFF header
                raf.writeBytes("RIFF")
                writeIntLE(raf, 36 + dataSize)
                raf.writeBytes("WAVE")
                // fmt chunk
                raf.writeBytes("fmt ")
                writeIntLE(raf, 16)
                writeShortLE(raf, 1) // PCM
                writeShortLE(raf, 1) // mono
                writeIntLE(raf, SAMPLE_RATE)
                writeIntLE(raf, byteRate)
                writeShortLE(raf, BYTES_PER_SAMPLE)
                writeShortLE(raf, 16) // bits per sample
                // data chunk
                raf.writeBytes("data")
                writeIntLE(raf, dataSize)
                // PCM data (little-endian)
                val byteBuffer = ByteArray(samples.size * BYTES_PER_SAMPLE)
                for (i in samples.indices) {
                    val v = samples[i].toInt()
                    byteBuffer[i * 2] = (v and 0xFF).toByte()
                    byteBuffer[i * 2 + 1] = (v shr 8 and 0xFF).toByte()
                }
                raf.write(byteBuffer)
            }
        }

        private fun writeIntLE(raf: RandomAccessFile, value: Int) {
            raf.write(value and 0xFF)
            raf.write(value shr 8 and 0xFF)
            raf.write(value shr 16 and 0xFF)
            raf.write(value shr 24 and 0xFF)
        }

        private fun writeShortLE(raf: RandomAccessFile, value: Int) {
            raf.write(value and 0xFF)
            raf.write(value shr 8 and 0xFF)
        }
    }

    /** 读取 WAV 文件的 PCM 数据时长（毫秒）。 */
    private fun wavDurationMs(file: File): Double {
        val dataBytes = file.length() - WAV_HEADER_SIZE
        val frames = dataBytes.toDouble() / BYTES_PER_SAMPLE
        return (frames / SAMPLE_RATE) * 1000.0
    }

    @Before
    fun setUp() {
        tempDir = Files.createTempDirectory("wav_trim_test").toFile()
    }

    @After
    fun tearDown() {
        tempDir.deleteRecursively()
    }

    @Test
    fun `live PCM stays unamplified even when playback clips`() {
        val file = File(tempDir, "gain.pcm")
        var live: ByteArray? = null
        recorder.onPcmChunk = { live = it }
        // 最后一项模拟复用缓冲区里不属于本次读取的旧采样。
        val samples = shortArrayOf(100, -100, 20000, -20000, 999)
        RandomAccessFile(file, "rw").use { output ->
            recorder.writePcmChunk(output, samples, 4)
        }
        samples.fill(0)
        assertArrayEquals(byteArrayOf(100, 0, -100, -1, 32, 78, -32, -79), live)
        assertArrayEquals(byteArrayOf(-36, 0, 36, -1, -1, 127, 0, -128), file.readBytes())
    }

    @Test
    fun `single loud window must not reduce 12416 ms of quiet audio to 428 ms`() {
        val samples = concat(
            silenceSamples(1000),
            speechSamples(4000, 80),
            silenceSamples(1500),
            speechSamples(4000, 80),
            silenceSamples(1916),
        )
        // 旧算法只有一个 2048 采样点窗口超过门槛，最终仅保留 120 + 128 + 180 毫秒。
        speechSamples(128, 3000).copyInto(samples, destinationOffset = 16 * 2048)
        val file = File(tempDir, "quiet.wav")
        writeWav(file, samples)
        val before = file.readBytes()
        assertEquals(12416.0, wavDurationMs(file), 0.0)

        // 两段语音覆盖 1000 至 10500 毫秒，首尾各保留 300 毫秒。
        recorder.trimRecording(file.absolutePath, 700, 10800, 12416)
        assertEquals(10100.0, wavDurationMs(file), 0.0)
        val after = file.readBytes()
        assertArrayEquals(
            before.copyOfRange(44 + 700 * 32, 44 + 10800 * 32),
            after.copyOfRange(44, after.size),
        )
    }

    @Test
    fun `invalid or stale ranges keep original bytes`() {
        val file = File(tempDir, "original.wav")
        writeWav(file, speechSamples(2000))
        val before = file.readBytes()
        recorder.trimRecording(file.absolutePath, 500, 100, 2000)
        recorder.trimRecording(file.absolutePath, 0, 428, 500)
        assertArrayEquals(before, file.readBytes())
    }

    @Test
    fun `trim preserves WAV header validity`() {
        val samples = concat(
            silenceSamples(1000),
            speechSamples(500),
            silenceSamples(1000),
        )
        val file = File(tempDir, "check_header.wav")
        writeWav(file, samples)

        recorder.trimRecording(file.absolutePath, 700, 1800, 2500)

        // 验证裁剪后的 WAV 头数据一致性。
        RandomAccessFile(file, "r").use { raf ->
            // RIFF chunk size
            raf.seek(4)
            val riffSize = readIntLE(raf)
            assertEquals(
                "RIFF size should match file size - 8",
                (file.length() - 8).toInt(),
                riffSize,
            )
            // data chunk size
            raf.seek(40)
            val dataSize = readIntLE(raf)
            assertEquals(
                "data size should match file size - 44",
                (file.length() - 44).toInt(),
                dataSize,
            )
        }
    }

    private fun readIntLE(raf: RandomAccessFile): Int {
        val b0 = raf.read()
        val b1 = raf.read()
        val b2 = raf.read()
        val b3 = raf.read()
        return b0 or (b1 shl 8) or (b2 shl 16) or (b3 shl 24)
    }
}
