package id.sela.sela.audio

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class PcmRingBufferTest {

    @Test
    fun snapshotHandlesWrapAroundAndPreservesOrder() {
        // 8000 Hz * 2 bytes * 10 sec = 160,000 bytes capacity
        val ring = PcmRingBuffer(sampleRate = 8000, bufferSeconds = 10)
        val bytesPerSec = 8000 * 2

        // Write 12 seconds worth of deterministic sequential bytes (wraps around 10s buffer)
        val totalToWrite = bytesPerSec * 12
        val chunk = ByteArray(bytesPerSec)
        for (sec in 0 until 12) {
            val marker = (sec + 1).toByte()
            chunk.fill(marker)
            ring.write(chunk, chunk.size)
        }

        assertEquals(10.0, ring.filledSeconds(), 0.01)

        // Snapshot last 3 seconds -> should be markers 10, 11, 12 in order
        val snap = ring.snapshot(3)
        assertEquals(3000L, snap.durationMs)
        assertEquals(bytesPerSec * 3, snap.pcmBytes.size)
        assertEquals(10.toByte(), snap.pcmBytes[0])
        assertEquals(11.toByte(), snap.pcmBytes[bytesPerSec])
        assertEquals(12.toByte(), snap.pcmBytes[bytesPerSec * 2])
    }

    @Test
    fun snapshotShorterThanRequestedDoesNotZeroPad() {
        val ring = PcmRingBuffer(sampleRate = 8000, bufferSeconds = 30)
        val twoSeconds = ByteArray(8000 * 2 * 2) { 7 }
        ring.write(twoSeconds, twoSeconds.size)

        val snap = ring.snapshot(15)
        assertEquals(twoSeconds.size, snap.pcmBytes.size)
        assertEquals(2000L, snap.durationMs)
        assertArrayEquals(twoSeconds, snap.pcmBytes)
    }

    @Test
    fun snapshotAlignsToTwoBytePcmBoundary() {
        val ring = PcmRingBuffer(sampleRate = 8000, bufferSeconds = 10)
        // Write odd number of bytes (1001 bytes)
        val odd = ByteArray(1001) { 5 }
        ring.write(odd, odd.size)

        val snap = ring.snapshot(5)
        assertEquals(1000, snap.pcmBytes.size)
        assertEquals(0, snap.pcmBytes.size % 2)
    }
}
