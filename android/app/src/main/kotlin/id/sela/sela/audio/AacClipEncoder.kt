package id.sela.sela.audio

import android.content.Context
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

/**
 * Encodes a raw 16-bit mono PCM snapshot into AAC-LC (.m4a) using system MediaCodec + MediaMuxer,
 * then writes an atomic JSON sidecar so Flutter can safely import into SQLite without cross-engine locking.
 */
object AacClipEncoder {
    private const val MIME_TYPE = "audio/mp4a-latm"
    private const val TIMEOUT_US = 10_000L
    private const val MIN_DURATION_MS = 500L

    data class SavedClip(
        val id: String,
        val filePath: String,
        val title: String,
        val createdAtMs: Long,
        val durationMs: Long,
        val sizeBytes: Long,
        val sampleRate: Int,
        val bitrateKbps: Int,
    ) {
        fun toMap(): Map<String, Any> = mapOf(
            "id" to id,
            "file_path" to filePath,
            "title" to title,
            "created_at" to createdAtMs,
            "duration_ms" to durationMs,
            "size_bytes" to sizeBytes,
            "sample_rate" to sampleRate,
            "bitrate_kbps" to bitrateKbps,
        )
    }

    fun getClipsDir(context: Context): File {
        val dir = File(context.filesDir, "clips")
        if (!dir.exists()) {
            dir.mkdirs()
        }
        return dir
    }

    fun encodeAndSave(
        context: Context,
        snapshot: PcmRingBuffer.SnapshotResult,
        bitrateKbps: Int,
    ): SavedClip? {
        val pcm = snapshot.pcmBytes
        if (pcm.isEmpty() || snapshot.durationMs < MIN_DURATION_MS) {
            return null
        }

        val sampleRate = snapshot.sampleRate
        val safeBitrateKbps = bitrateKbps.coerceIn(24, 128)
        val bitrateBps = safeBitrateKbps * 1000
        val id = UUID.randomUUID().toString()
        val createdAtMs = System.currentTimeMillis()
        val clipsDir = getClipsDir(context)
        val outputFile = File(clipsDir, "$id.m4a")
        val tmpOutputFile = File(clipsDir, "$id.m4a.tmp")

        var codec: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        var trackIndex = -1
        var lastPtsUs = -1L

        try {
            val format = MediaFormat.createAudioFormat(MIME_TYPE, sampleRate, 1).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, bitrateBps)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16 * 1024)
            }

            codec = MediaCodec.createEncoderByType(MIME_TYPE)
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()

            muxer = MediaMuxer(tmpOutputFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

            val bufferInfo = MediaCodec.BufferInfo()
            var inputOffset = 0
            var inputDone = false
            var outputDone = false
            var samplesEncoded = 0L

            while (!outputDone) {
                if (!inputDone) {
                    val inputIndex = codec.dequeueInputBuffer(TIMEOUT_US)
                    if (inputIndex >= 0) {
                        val inputBuffer = codec.getInputBuffer(inputIndex)
                        if (inputBuffer != null) {
                            inputBuffer.clear()
                            if (inputOffset >= pcm.size) {
                                val eosPtsUs = (samplesEncoded * 1_000_000L) / sampleRate
                                codec.queueInputBuffer(
                                    inputIndex,
                                    0,
                                    0,
                                    eosPtsUs,
                                    MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                                )
                                inputDone = true
                            } else {
                                var chunkSize = (pcm.size - inputOffset)
                                    .coerceAtMost(inputBuffer.remaining())
                                // Keep 16-bit sample boundary.
                                chunkSize -= chunkSize % PcmRingBuffer.BYTES_PER_SAMPLE
                                if (chunkSize <= 0) {
                                    val eosPtsUs = (samplesEncoded * 1_000_000L) / sampleRate
                                    codec.queueInputBuffer(
                                        inputIndex,
                                        0,
                                        0,
                                        eosPtsUs,
                                        MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                                    )
                                    inputDone = true
                                } else {
                                    inputBuffer.put(pcm, inputOffset, chunkSize)
                                    val ptsUs = (samplesEncoded * 1_000_000L) / sampleRate
                                    samplesEncoded += chunkSize / PcmRingBuffer.BYTES_PER_SAMPLE
                                    inputOffset += chunkSize
                                    codec.queueInputBuffer(inputIndex, 0, chunkSize, ptsUs, 0)
                                }
                            }
                        }
                    }
                }

                val outputIndex = codec.dequeueOutputBuffer(bufferInfo, TIMEOUT_US)
                when {
                    outputIndex == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                        // Retry loop.
                    }
                    outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        if (!muxerStarted) {
                            trackIndex = muxer.addTrack(codec.outputFormat)
                            muxer.start()
                            muxerStarted = true
                        }
                    }
                    outputIndex >= 0 -> {
                        val encodedData = codec.getOutputBuffer(outputIndex)
                        if (encodedData != null) {
                            val isCodecConfig = (bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0
                            if (!isCodecConfig && bufferInfo.size > 0 && muxerStarted) {
                                encodedData.position(bufferInfo.offset)
                                encodedData.limit(bufferInfo.offset + bufferInfo.size)
                                // Enforce strictly monotonic presentationTimeUs.
                                val safePts = if (bufferInfo.presentationTimeUs <= lastPtsUs) {
                                    lastPtsUs + 1L
                                } else {
                                    bufferInfo.presentationTimeUs
                                }
                                lastPtsUs = safePts
                                bufferInfo.presentationTimeUs = safePts
                                muxer.writeSampleData(trackIndex, encodedData, bufferInfo)
                            }
                        }
                        val isEos = (bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                        codec.releaseOutputBuffer(outputIndex, false)
                        if (isEos) {
                            outputDone = true
                        }
                    }
                }
            }

            // Release muxer before renaming.
            if (muxerStarted) {
                muxer.stop()
            }
            muxer.release()
            muxer = null
            muxerStarted = false

            codec.stop()
            codec.release()
            codec = null

            if (!tmpOutputFile.renameTo(outputFile)) {
                tmpOutputFile.copyTo(outputFile, overwrite = true)
                tmpOutputFile.delete()
            }

            val sizeBytes = outputFile.length()
            val title = formatDefaultTitle(createdAtMs)
            val savedClip = SavedClip(
                id = id,
                filePath = outputFile.absolutePath,
                title = title,
                createdAtMs = createdAtMs,
                durationMs = snapshot.durationMs,
                sizeBytes = sizeBytes,
                sampleRate = sampleRate,
                bitrateKbps = safeBitrateKbps,
            )

            writeSidecarAtomic(clipsDir, savedClip)
            return savedClip
        } catch (t: Throwable) {
            if (tmpOutputFile.exists()) tmpOutputFile.delete()
            if (outputFile.exists()) outputFile.delete()
            throw t
        } finally {
            try {
                if (muxerStarted) muxer?.stop()
            } catch (_: Throwable) {
            }
            try {
                muxer?.release()
            } catch (_: Throwable) {
            }
            try {
                codec?.stop()
            } catch (_: Throwable) {
            }
            try {
                codec?.release()
            } catch (_: Throwable) {
            }
        }
    }

    private fun writeSidecarAtomic(clipsDir: File, clip: SavedClip) {
        val json = JSONObject().apply {
            put("id", clip.id)
            put("file_path", clip.filePath)
            put("title", clip.title)
            put("created_at", clip.createdAtMs)
            put("duration_ms", clip.durationMs)
            put("size_bytes", clip.sizeBytes)
            put("sample_rate", clip.sampleRate)
            put("bitrate_kbps", clip.bitrateKbps)
        }
        val tmpFile = File(clipsDir, "${clip.id}.json.tmp")
        val finalFile = File(clipsDir, "${clip.id}.json")
        FileOutputStream(tmpFile).use { fos ->
            fos.write(json.toString().toByteArray(Charsets.UTF_8))
            fos.flush()
            fos.fd.sync()
        }
        if (!tmpFile.renameTo(finalFile)) {
            tmpFile.copyTo(finalFile, overwrite = true)
            tmpFile.delete()
        }
    }

    private fun formatDefaultTitle(epochMs: Long): String {
        val sdf = SimpleDateFormat("HH:mm", Locale.getDefault())
        return "Klip ${sdf.format(Date(epochMs))}"
    }
}
