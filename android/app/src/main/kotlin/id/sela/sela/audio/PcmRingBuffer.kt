package id.sela.sela.audio

/**
 * Thread-safe in-memory circular buffer for raw 16-bit mono PCM audio.
 * Zero disk writes and zero encoding happen while buffering.
 */
class PcmRingBuffer(
    sampleRate: Int,
    bufferSeconds: Int,
) {
    private val lock = Any()

    @Volatile
    var sampleRate: Int = sampleRate
        private set

    @Volatile
    var bufferSeconds: Int = bufferSeconds
        private set

    private var buffer: ByteArray
    private var writePos: Int = 0
    private var availableBytes: Int = 0

    init {
        val safeRate = sampleRate.coerceIn(8000, 48000)
        val safeSec = bufferSeconds.coerceIn(10, 600)
        this.sampleRate = safeRate
        this.bufferSeconds = safeSec
        this.buffer = ByteArray(safeRate * BYTES_PER_SAMPLE * safeSec)
    }

    val capacityBytes: Int
        get() = synchronized(lock) { buffer.size }

    val bytesPerSecond: Int
        get() = sampleRate * BYTES_PER_SAMPLE

    fun write(data: ByteArray, length: Int) {
        if (length <= 0) return
        synchronized(lock) {
            val cap = buffer.size
            if (cap == 0) return

            val actualLen = length.coerceAtMost(data.size)
            var offset = 0
            var remaining = actualLen

            // If incoming chunk is larger than total capacity, keep only its tail.
            if (remaining > cap) {
                offset = remaining - cap
                remaining = cap
            }

            while (remaining > 0) {
                val spaceToEnd = cap - writePos
                val chunk = remaining.coerceAtMost(spaceToEnd)
                System.arraycopy(data, offset, buffer, writePos, chunk)
                writePos = (writePos + chunk) % cap
                offset += chunk
                remaining -= chunk
            }

            availableBytes = (availableBytes + actualLen).coerceAtMost(cap)
        }
    }

    /**
     * Copies the most recent [durationSec] seconds of PCM data without padding.
     * Always aligns to 2-byte PCM 16-bit sample boundaries.
     */
    fun snapshot(durationSec: Int): SnapshotResult {
        synchronized(lock) {
            val safeDuration = durationSec.coerceAtLeast(1)
            val rate = sampleRate
            val requestedBytes = safeDuration * rate * BYTES_PER_SAMPLE
            var copyLen = requestedBytes.coerceAtMost(availableBytes)
            // Keep sample alignment (2 bytes per 16-bit sample).
            copyLen -= copyLen % BYTES_PER_SAMPLE

            if (copyLen <= 0) {
                return SnapshotResult(ByteArray(0), rate, 0L)
            }

            val cap = buffer.size
            val out = ByteArray(copyLen)
            var startPos = writePos - copyLen
            if (startPos < 0) startPos += cap

            val firstPart = (cap - startPos).coerceAtMost(copyLen)
            System.arraycopy(buffer, startPos, out, 0, firstPart)
            if (firstPart < copyLen) {
                System.arraycopy(buffer, 0, out, firstPart, copyLen - firstPart)
            }

            val durationMs = (copyLen.toLong() * 1000L) / (rate.toLong() * BYTES_PER_SAMPLE)
            return SnapshotResult(out, rate, durationMs)
        }
    }

    fun filledSeconds(): Double {
        synchronized(lock) {
            val bps = sampleRate * BYTES_PER_SAMPLE
            if (bps <= 0) return 0.0
            return availableBytes.toDouble() / bps.toDouble()
        }
    }

    fun clear() {
        synchronized(lock) {
            writePos = 0
            availableBytes = 0
        }
    }

    fun reconfigure(newSampleRate: Int, newBufferSeconds: Int) {
        val safeRate = newSampleRate.coerceIn(8000, 48000)
        val safeSec = newBufferSeconds.coerceIn(10, 600)
        synchronized(lock) {
            if (safeRate == sampleRate && safeSec == bufferSeconds) return
            sampleRate = safeRate
            bufferSeconds = safeSec
            buffer = ByteArray(safeRate * BYTES_PER_SAMPLE * safeSec)
            writePos = 0
            availableBytes = 0
        }
    }

    data class SnapshotResult(
        val pcmBytes: ByteArray,
        val sampleRate: Int,
        val durationMs: Long,
    )

    companion object {
        const val BYTES_PER_SAMPLE = 2 // 16-bit mono
    }
}
