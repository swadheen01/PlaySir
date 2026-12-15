package com.playsir.playsir

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Decoding helpers built on MediaExtractor + MediaCodec, so every format the
 * phone can play (MP3, AAC/M4A, FLAC, OGG, Opus, WAV...) can be measured and cut.
 */
object AudioTools {

    private const val TIMEOUT_US = 10_000L

    /**
     * Decodes [path] and hands 16-bit interleaved PCM to [onPcm] with the
     * presentation time of the chunk's first frame. Return false from [onPcm]
     * to stop early.
     */
    private fun decode(
        path: String,
        startUs: Long,
        stopAfterUs: Long,
        onFormat: (sampleRate: Int, channels: Int, durationUs: Long) -> Unit,
        onPcm: (samples: ShortArray, count: Int, ptsUs: Long) -> Boolean,
    ) {
        val extractor = MediaExtractor()
        extractor.setDataSource(path)
        var codec: MediaCodec? = null
        try {
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)
                    ?.startsWith("audio/") == true
            } ?: throw IllegalArgumentException("No audio track in file")
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            val durationUs =
                if (format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) else 0L
            var sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var pcmEncoding = AudioFormat.ENCODING_PCM_16BIT
            onFormat(sampleRate, channels, durationUs)

            codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec.configure(format, null, null, 0)
            codec.start()
            if (startUs > 0) extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var shorts = ShortArray(0)
            while (!outputDone) {
                if (!inputDone) {
                    val inIndex = codec.dequeueInputBuffer(TIMEOUT_US)
                    if (inIndex >= 0) {
                        val buffer = codec.getInputBuffer(inIndex)!!
                        val size = extractor.readSampleData(buffer, 0)
                        val time = extractor.sampleTime
                        if (size < 0 || (stopAfterUs in 1 until time)) {
                            codec.queueInputBuffer(inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(inIndex, 0, size, time, 0)
                            extractor.advance()
                        }
                    }
                }
                val outIndex = codec.dequeueOutputBuffer(info, TIMEOUT_US)
                if (outIndex >= 0) {
                    var keepGoing = true
                    if (info.size > 0) {
                        val out = codec.getOutputBuffer(outIndex)!!
                        out.position(info.offset)
                        out.limit(info.offset + info.size)
                        val count: Int
                        if (pcmEncoding == AudioFormat.ENCODING_PCM_FLOAT) {
                            val floats = out.order(ByteOrder.nativeOrder()).asFloatBuffer()
                            count = floats.remaining()
                            if (shorts.size < count) shorts = ShortArray(count)
                            for (i in 0 until count) {
                                val v = floats.get().coerceIn(-1f, 1f)
                                shorts[i] = (v * Short.MAX_VALUE).toInt().toShort()
                            }
                        } else {
                            val buf = out.order(ByteOrder.nativeOrder()).asShortBuffer()
                            count = buf.remaining()
                            if (shorts.size < count) shorts = ShortArray(count)
                            buf.get(shorts, 0, count)
                        }
                        keepGoing = onPcm(shorts, count, info.presentationTimeUs)
                    }
                    codec.releaseOutputBuffer(outIndex, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0 || !keepGoing) {
                        outputDone = true
                    }
                } else if (outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val out = codec.outputFormat
                    sampleRate = out.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = out.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    if (Build.VERSION.SDK_INT >= 24 && out.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                        pcmEncoding = out.getInteger(MediaFormat.KEY_PCM_ENCODING)
                    }
                    onFormat(sampleRate, channels, durationUs)
                }
            }
        } finally {
            try {
                codec?.stop()
            } catch (ignored: Exception) {
            }
            codec?.release()
            extractor.release()
        }
    }

    /** Peak level (0..1) of [buckets] equal slices of the whole file. */
    fun waveform(path: String, buckets: Int): List<Double> {
        val peaks = DoubleArray(buckets)
        var rate = 44100
        var channels = 2
        var durationUs = 0L
        decode(path, 0, 0, { r, c, d ->
            rate = r; channels = max(1, c); durationUs = d
        }) { samples, count, ptsUs ->
            if (durationUs <= 0) return@decode false
            val frames = count / channels
            // Every 8th frame is plenty for a 120-bar overview.
            var f = 0
            while (f < frames) {
                val timeUs = ptsUs + f * 1_000_000L / rate
                val bucket = ((timeUs * buckets) / durationUs).toInt().coerceIn(0, buckets - 1)
                val v = abs(samples[f * channels].toInt()) / 32768.0
                if (v > peaks[bucket]) peaks[bucket] = v
                f += 8
            }
            true
        }
        val top = peaks.maxOrNull()?.takeIf { it > 0 } ?: 1.0
        return peaks.map { it / top }
    }

    /**
     * Writes [startMs]..[endMs] of [path] to [outPath] as 16-bit WAV, with
     * optional linear fades. WAV keeps it lossless and plays as a ringtone on
     * every Android version.
     */
    fun cut(path: String, startMs: Long, endMs: Long, fadeInMs: Long, fadeOutMs: Long, outPath: String): String {
        val startUs = startMs * 1000
        val endUs = endMs * 1000
        val out = File(outPath)
        out.parentFile?.mkdirs()
        val raf = RandomAccessFile(out, "rw")
        raf.setLength(0)
        raf.write(ByteArray(44)) // Header placeholder, filled in at the end.
        var rate = 44100
        var channels = 2
        var dataBytes = 0L
        val buffer = ByteBuffer.allocate(64 * 1024).order(ByteOrder.LITTLE_ENDIAN)
        try {
            decode(path, startUs, endUs, { r, c, _ -> rate = r; channels = max(1, c) }) { samples, count, ptsUs ->
                val frames = count / channels
                for (f in 0 until frames) {
                    val timeUs = ptsUs + f * 1_000_000L / rate
                    if (timeUs < startUs) continue
                    if (timeUs >= endUs) return@decode false
                    val fromStart = (timeUs - startUs) / 1000.0
                    val toEnd = (endUs - timeUs) / 1000.0
                    var gain = 1.0
                    if (fadeInMs > 0) gain = min(gain, fromStart / fadeInMs)
                    if (fadeOutMs > 0) gain = min(gain, toEnd / fadeOutMs)
                    for (c in 0 until channels) {
                        val v = (samples[f * channels + c] * gain).toInt()
                            .coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
                        if (buffer.remaining() < 2) {
                            raf.write(buffer.array(), 0, buffer.position())
                            buffer.clear()
                        }
                        buffer.putShort(v.toShort())
                        dataBytes += 2
                    }
                }
                true
            }
            raf.write(buffer.array(), 0, buffer.position())
            raf.seek(0)
            raf.write(wavHeader(dataBytes, rate, channels))
        } finally {
            raf.close()
        }
        if (dataBytes == 0L) {
            out.delete()
            throw IllegalStateException("Nothing was decoded in that range")
        }
        return out.path
    }

    private fun wavHeader(dataBytes: Long, rate: Int, channels: Int): ByteArray {
        val h = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        val byteRate = rate * channels * 2
        h.put("RIFF".toByteArray()); h.putInt((36 + dataBytes).toInt())
        h.put("WAVE".toByteArray()); h.put("fmt ".toByteArray())
        h.putInt(16); h.putShort(1); h.putShort(channels.toShort())
        h.putInt(rate); h.putInt(byteRate); h.putShort((channels * 2).toShort()); h.putShort(16)
        h.put("data".toByteArray()); h.putInt(dataBytes.toInt())
        return h.array()
    }
}
