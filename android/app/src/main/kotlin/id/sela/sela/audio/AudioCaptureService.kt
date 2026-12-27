package id.sela.sela.audio

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioRecordingConfiguration
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Process
import android.service.quicksettings.TileService
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import id.sela.sela.MainActivity
import id.sela.sela.R
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.sqrt

/**
 * ForegroundService holding a RAM-only PCM rolling buffer via AudioRecord.
 * Encodes to .m4a only when a clip is explicitly requested.
 */
class AudioCaptureService : Service() {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val encodeExecutor = Executors.newSingleThreadExecutor()
    private val running = AtomicBoolean(false)

    private var recordThread: Thread? = null
    private var audioRecord: AudioRecord? = null
    private var ringBuffer = PcmRingBuffer(DEFAULT_SAMPLE_RATE, DEFAULT_BUFFER_SEC)

    private var sampleRate: Int = DEFAULT_SAMPLE_RATE
    private var bitrateKbps: Int = DEFAULT_BITRATE_KBPS
    private var bufferSeconds: Int = DEFAULT_BUFFER_SEC
    private var quickActionSec: Int = DEFAULT_QUICK_ACTION_SEC

    private var recordingCallback: AudioManager.AudioRecordingCallback? = null

    private val notificationTick = object : Runnable {
        override fun run() {
            if (!running.get()) return
            val filled = ringBuffer.filledSeconds().toInt().coerceAtMost(bufferSeconds)
            updateNotification(statusText = "Siaga \u2022 ${formatSec(filled)} / ${formatSec(bufferSeconds)}")
            emitStatus(
                status = currentStatus,
                filledSeconds = ringBuffer.filledSeconds(),
                capacitySeconds = bufferSeconds,
                amplitude = if (isUiForeground) lastAmplitude else null,
            )
            // Update notification gently every 5 seconds while standby to minimize wakeups.
            val delay = if (isUiForeground) 1000L else 5000L
            mainHandler.postDelayed(this, delay)
        }
    }

    @Volatile
    private var lastAmplitude: Double = 0.0

    override fun onCreate() {
        super.onCreate()
        loadConfig()
        ringBuffer = PcmRingBuffer(sampleRate, bufferSeconds)
        createNotificationChannels()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> startCapture()
            ACTION_STOP -> stopCapture(nextStatus = STATUS_IDLE, errorMessage = null)
            ACTION_CLIP_QUICK -> saveClipAsync(quickActionSec)
            ACTION_CLIP_60 -> saveClipAsync(60)
            ACTION_CLIP_CUSTOM -> {
                val dur = intent.getIntExtra(EXTRA_DURATION_SEC, quickActionSec)
                saveClipAsync(dur)
            }
            ACTION_UPDATE_CONFIG -> {
                val newSampleRate = intent.getIntExtra(EXTRA_SAMPLE_RATE, sampleRate)
                val newBitrate = intent.getIntExtra(EXTRA_BITRATE_KBPS, bitrateKbps)
                val newBufferSec = intent.getIntExtra(EXTRA_BUFFER_SEC, bufferSeconds)
                val newQuickSec = intent.getIntExtra(EXTRA_QUICK_ACTION_SEC, quickActionSec)
                applyConfig(newSampleRate, newBitrate, newBufferSec, newQuickSec)
            }
            else -> {
                // Service restarted by system? Do not silently burn battery if stopped.
                if (!running.get()) {
                    stopSelf()
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        stopCaptureInternal(nextStatus = STATUS_IDLE, errorMessage = null, stopService = false)
        encodeExecutor.shutdown()
        super.onDestroy()
    }

    private fun startCapture() {
        if (running.get()) {
            emitStatus(currentStatus, ringBuffer.filledSeconds(), bufferSeconds, null)
            return
        }

        if (!hasMicPermission(this)) {
            currentStatus = STATUS_INTERRUPTED
            postAlertNotification("Izin mikrofon diperlukan untuk mulai merekam.")
            emitStatus(STATUS_INTERRUPTED, 0.0, bufferSeconds, null, "Izin mikrofon belum diberikan.")
            stopSelf()
            return
        }

        loadConfig()
        ringBuffer.reconfigure(sampleRate, bufferSeconds)
        ringBuffer.clear()

        val initialNotif = buildForegroundNotification("Menyiapkan mikrofon...")
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    initialNotif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
                )
            } else {
                startForeground(NOTIFICATION_ID, initialNotif)
            }
        } catch (e: SecurityException) {
            currentStatus = STATUS_INTERRUPTED
            postAlertNotification("Izin mikrofon diperlukan untuk mulai merekam.")
            emitStatus(STATUS_INTERRUPTED, 0.0, bufferSeconds, null, "Izin mikrofon ditolak oleh sistem.")
            stopSelf()
            return
        } catch (t: Throwable) {
            currentStatus = STATUS_ERROR
            postAlertNotification("Layanan audio tidak dapat dijalankan di latar belakang.")
            emitStatus(STATUS_ERROR, 0.0, bufferSeconds, null, "Gagal memulai foreground service.")
            stopSelf()
            return
        }

        val minBufSize = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBufSize == AudioRecord.ERROR || minBufSize == AudioRecord.ERROR_BAD_VALUE) {
            stopCapture(STATUS_ERROR, "Format audio tidak didukung perangkat.")
            return
        }

        val recordBufSize = (minBufSize * 2).coerceAtLeast(sampleRate * 2 / 4)
        val recorder = try {
            AudioRecord(
                MediaRecorder.AudioSource.MIC,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                recordBufSize,
            )
        } catch (e: SecurityException) {
            stopCapture(STATUS_INTERRUPTED, "Izin mikrofon dicabut.")
            return
        } catch (t: Throwable) {
            stopCapture(STATUS_ERROR, "Gagal membuka mikrofon.")
            return
        }

        if (recorder.state != AudioRecord.STATE_INITIALIZED) {
            recorder.release()
            stopCapture(STATUS_INTERRUPTED, "Mikrofon sedang dipakai aplikasi lain.")
            return
        }

        try {
            recorder.startRecording()
        } catch (t: Throwable) {
            recorder.release()
            stopCapture(STATUS_INTERRUPTED, "Mikrofon tidak bisa diakses saat ini.")
            return
        }

        audioRecord = recorder
        running.set(true)
        currentStatus = STATUS_RECORDING
        activeInstance = this
        registerMicConflictCallback()
        updateQuickTile()

        recordThread = Thread({
            Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
            val chunkSize = (sampleRate / 10).coerceAtLeast(512) * 2 // ~100ms chunks
            val readBuf = ByteArray(chunkSize)
            var lastAmpEmitMs = 0L

            while (running.get()) {
                val read = try {
                    recorder.read(readBuf, 0, readBuf.size)
                } catch (_: Throwable) {
                    -1
                }

                if (read > 0) {
                    ringBuffer.write(readBuf, read)

                    // Only compute & push amplitude when Flutter UI is actively in foreground.
                    if (isUiForeground) {
                        val now = System.currentTimeMillis()
                        if (now - lastAmpEmitMs >= 100L) {
                            lastAmpEmitMs = now
                            val amp = computeRmsNormalized(readBuf, read)
                            lastAmplitude = amp
                            emitAmplitude(amp, ringBuffer.filledSeconds())
                        }
                    }
                } else if (read == AudioRecord.ERROR_INVALID_OPERATION || read == AudioRecord.ERROR_DEAD_OBJECT) {
                    mainHandler.post {
                        if (running.get()) {
                            stopCapture(STATUS_INTERRUPTED, "Mikrofon diambil alih aplikasi lain.")
                            postAlertNotification("Kilas dijeda karena mikrofon dipakai aplikasi lain.")
                        }
                    }
                    break
                }
            }
        }, "SelaAudioRead").apply {
            isDaemon = true
            start()
        }

        updateNotification("Siaga \u2022 00:00 / ${formatSec(bufferSeconds)}")
        emitStatus(STATUS_RECORDING, 0.0, bufferSeconds, null)
        mainHandler.removeCallbacks(notificationTick)
        mainHandler.postDelayed(notificationTick, 1000L)
    }

    private fun saveClipAsync(requestedSec: Int) {
        if (!running.get()) {
            emitStatus(currentStatus, 0.0, bufferSeconds, null, "Buffer belum aktif.")
            return
        }

        val snapshot = ringBuffer.snapshot(requestedSec)
        if (snapshot.pcmBytes.isEmpty() || snapshot.durationMs < 500L) {
            updateNotification("Durasi belum cukup (< 0,5 dtk)")
            return
        }

        val activeBitrate = bitrateKbps
        encodeExecutor.execute {
            try {
                val saved = AacClipEncoder.encodeAndSave(applicationContext, snapshot, activeBitrate)
                if (saved != null) {
                    mainHandler.post {
                        val durSec = (saved.durationMs / 1000L).coerceAtLeast(1L)
                        val kb = (saved.sizeBytes / 1024L).coerceAtLeast(1L)
                        if (running.get()) {
                            updateNotification("Tersimpan \u2022 ${durSec} dtk \u2022 ${kb} KB")
                        }
                        listener?.onClipSaved(saved.toMap())
                    }
                }
            } catch (t: Throwable) {
                mainHandler.post {
                    listener?.onError("Gagal menyimpan klip: ${t.message ?: "kesalahan encoder"}")
                }
            }
        }
    }

    private fun applyConfig(newSampleRate: Int, newBitrate: Int, newBufferSec: Int, newQuickSec: Int) {
        val sampleChanged = newSampleRate != sampleRate
        val bufferChanged = newBufferSec != bufferSeconds
        sampleRate = newSampleRate.coerceIn(8000, 48000)
        bitrateKbps = newBitrate.coerceIn(24, 128)
        bufferSeconds = newBufferSec.coerceIn(10, 600)
        quickActionSec = newQuickSec.coerceIn(5, 300)

        saveConfig()

        if (running.get()) {
            if (sampleChanged) {
                // Restart AudioRecord cleanly for new sample rate.
                stopCaptureInternal(STATUS_IDLE, null, stopService = false)
                startCapture()
            } else if (bufferChanged) {
                ringBuffer.reconfigure(sampleRate, bufferSeconds)
                updateNotification("Siaga \u2022 00:00 / ${formatSec(bufferSeconds)}")
                emitStatus(STATUS_RECORDING, 0.0, bufferSeconds, null)
            } else {
                updateNotification("Siaga \u2022 ${formatSec(ringBuffer.filledSeconds().toInt())} / ${formatSec(bufferSeconds)}")
            }
        }
    }

    private fun stopCapture(nextStatus: String, errorMessage: String?) {
        stopCaptureInternal(nextStatus, errorMessage, stopService = true)
    }

    private fun stopCaptureInternal(nextStatus: String, errorMessage: String?, stopService: Boolean) {
        running.set(false)
        mainHandler.removeCallbacks(notificationTick)
        unregisterMicConflictCallback()

        val recorder = audioRecord
        audioRecord = null
        try {
            recordThread?.join(500L)
        } catch (_: InterruptedException) {
        }
        recordThread = null

        try {
            if (recorder?.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                recorder.stop()
            }
        } catch (_: Throwable) {
        }
        try {
            recorder?.release()
        } catch (_: Throwable) {
        }

        ringBuffer.clear()
        lastAmplitude = 0.0
        currentStatus = nextStatus
        activeInstance = null
        updateQuickTile()

        emitStatus(nextStatus, 0.0, bufferSeconds, null, errorMessage)

        if (stopService) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            stopSelf()
        }
    }

    private fun registerMicConflictCallback() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        val callback = object : AudioManager.AudioRecordingCallback() {
            override fun onRecordingConfigChanged(configs: MutableList<AudioRecordingConfiguration>) {
                val mySessionId = audioRecord?.audioSessionId ?: return
                val mine = configs.firstOrNull { it.clientAudioSessionId == mySessionId }
                if (mine != null && mine.isClientSilenced && running.get()) {
                    mainHandler.post {
                        if (running.get()) {
                            stopCapture(STATUS_INTERRUPTED, "Mikrofon dibisukan oleh aplikasi lain.")
                            postAlertNotification("Kilas dijeda karena mikrofon dipakai aplikasi lain.")
                        }
                    }
                }
            }
        }
        recordingCallback = callback
        audioManager.registerAudioRecordingCallback(callback, mainHandler)
    }

    private fun unregisterMicConflictCallback() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        val cb = recordingCallback ?: return
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        audioManager.unregisterAudioRecordingCallback(cb)
        recordingCallback = null
    }

    private fun computeRmsNormalized(buffer: ByteArray, length: Int): Double {
        if (length < 2) return 0.0
        var sumSq = 0.0
        var count = 0
        var i = 0
        while (i + 1 < length) {
            val lo = buffer[i].toInt() and 0xFF
            val hi = buffer[i + 1].toInt()
            val sample = (hi shl 8) or lo
            val normalized = sample / 32768.0
            sumSq += normalized * normalized
            count++
            i += 2
        }
        if (count == 0) return 0.0
        val rms = sqrt(sumSq / count)
        // Mild visual scaling for quiet speech so the thin level bar reads clearly.
        return (rms * 3.2).coerceIn(0.0, 1.0)
    }

    private fun loadConfig() {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sampleRate = prefs.getInt(KEY_SAMPLE_RATE, DEFAULT_SAMPLE_RATE)
        bitrateKbps = prefs.getInt(KEY_BITRATE_KBPS, DEFAULT_BITRATE_KBPS)
        bufferSeconds = prefs.getInt(KEY_BUFFER_SEC, DEFAULT_BUFFER_SEC)
        quickActionSec = prefs.getInt(KEY_QUICK_ACTION_SEC, DEFAULT_QUICK_ACTION_SEC)
    }

    private fun saveConfig() {
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            .putInt(KEY_SAMPLE_RATE, sampleRate)
            .putInt(KEY_BITRATE_KBPS, bitrateKbps)
            .putInt(KEY_BUFFER_SEC, bufferSeconds)
            .putInt(KEY_QUICK_ACTION_SEC, quickActionSec)
            .apply()
    }

    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val captureChannel = NotificationChannel(
            CHANNEL_ID,
            "Status Buffer Kilas",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Menampilkan status buffer audio dan tombol simpan cepat."
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }
        nm.createNotificationChannel(captureChannel)

        val alertChannel = NotificationChannel(
            ALERT_CHANNEL_ID,
            "Peringatan Mikrofon",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "Memberitahu jika perekaman terjeda karena konflik mikrofon atau izin."
        }
        nm.createNotificationChannel(alertChannel)
    }

    private fun buildForegroundNotification(statusText: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val clipQuickIntent = Intent(this, AudioCaptureService::class.java).apply {
            action = ACTION_CLIP_QUICK
        }
        val clipQuickPending = PendingIntent.getService(
            this,
            1,
            clipQuickIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val secondarySec = if (quickActionSec == 60) 30 else 60
        val clipSecondaryIntent = Intent(this, AudioCaptureService::class.java).apply {
            action = ACTION_CLIP_CUSTOM
            putExtra(EXTRA_DURATION_SEC, secondarySec)
        }
        val clipSecondaryPending = PendingIntent.getService(
            this,
            2,
            clipSecondaryIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val stopIntent = Intent(this, AudioCaptureService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            3,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_sela)
            .setContentTitle("Kilas")
            .setContentText(statusText)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(openPending)
            .addAction(0, "Simpan $quickActionSec dtk", clipQuickPending)
            .addAction(0, "Simpan $secondarySec dtk", clipSecondaryPending)
            .addAction(0, "Stop", stopPending)
            .build()
    }

    private fun updateNotification(statusText: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIFICATION_ID, buildForegroundNotification(statusText))
    }

    private fun postAlertNotification(message: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val openIntent = Intent(this, MainActivity::class.java)
        val openPending = PendingIntent.getActivity(
            this,
            10,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(this, ALERT_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_sela)
            .setContentTitle("Kilas")
            .setContentText(message)
            .setAutoCancel(true)
            .setContentIntent(openPending)
            .build()
        nm.notify(ALERT_NOTIFICATION_ID, notification)
    }

    private fun updateQuickTile() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try {
                TileService.requestListeningState(
                    this,
                    ComponentName(this, SelaTileService::class.java),
                )
            } catch (_: Throwable) {
            }
        }
    }

    private fun emitStatus(
        status: String,
        filledSeconds: Double,
        capacitySeconds: Int,
        amplitude: Double?,
        errorMessage: String? = null,
    ) {
        mainHandler.post {
            listener?.onStatusChanged(status, filledSeconds, capacitySeconds, amplitude, errorMessage)
        }
    }

    private fun emitAmplitude(amplitude: Double, filledSeconds: Double) {
        if (!isUiForeground) return
        mainHandler.post {
            if (isUiForeground) {
                listener?.onAmplitude(amplitude, filledSeconds, bufferSeconds)
            }
        }
    }

    private fun formatSec(totalSec: Int): String {
        val m = totalSec / 60
        val s = totalSec % 60
        return String.format("%02d:%02d", m, s)
    }

    interface EngineListener {
        fun onStatusChanged(
            status: String,
            filledSeconds: Double,
            capacitySeconds: Int,
            amplitude: Double?,
            errorMessage: String?,
        )
        fun onAmplitude(amplitude: Double, filledSeconds: Double, capacitySeconds: Int)
        fun onClipSaved(metadata: Map<String, Any>)
        fun onError(message: String)
    }

    companion object {
        const val PREFS_NAME = "sela_engine_prefs"
        const val KEY_SAMPLE_RATE = "sample_rate"
        const val KEY_BITRATE_KBPS = "bitrate_kbps"
        const val KEY_BUFFER_SEC = "buffer_sec"
        const val KEY_QUICK_ACTION_SEC = "quick_action_sec"

        const val DEFAULT_SAMPLE_RATE = 16000
        const val DEFAULT_BITRATE_KBPS = 32
        const val DEFAULT_BUFFER_SEC = 60
        const val DEFAULT_QUICK_ACTION_SEC = 30

        const val STATUS_IDLE = "idle"
        const val STATUS_RECORDING = "recording"
        const val STATUS_INTERRUPTED = "interrupted"
        const val STATUS_ERROR = "error"

        const val ACTION_START = "id.sela.sela.action.START"
        const val ACTION_STOP = "id.sela.sela.action.STOP"
        const val ACTION_CLIP_QUICK = "id.sela.sela.action.CLIP_QUICK"
        const val ACTION_CLIP_60 = "id.sela.sela.action.CLIP_60"
        const val ACTION_CLIP_CUSTOM = "id.sela.sela.action.CLIP_CUSTOM"
        const val ACTION_UPDATE_CONFIG = "id.sela.sela.action.UPDATE_CONFIG"

        const val EXTRA_DURATION_SEC = "duration_sec"
        const val EXTRA_SAMPLE_RATE = "sample_rate"
        const val EXTRA_BITRATE_KBPS = "bitrate_kbps"
        const val EXTRA_BUFFER_SEC = "buffer_sec"
        const val EXTRA_QUICK_ACTION_SEC = "quick_action_sec"

        private const val CHANNEL_ID = "sela_capture_channel"
        private const val ALERT_CHANNEL_ID = "sela_alert_channel"
        private const val NOTIFICATION_ID = 4101
        private const val ALERT_NOTIFICATION_ID = 4102

        @Volatile
        var currentStatus: String = STATUS_IDLE

        @Volatile
        var isUiForeground: Boolean = false

        @Volatile
        var listener: EngineListener? = null

        @Volatile
        private var activeInstance: AudioCaptureService? = null

        fun isRunning(): Boolean = activeInstance?.running?.get() == true

        fun getCurrentFilledSeconds(): Double = activeInstance?.ringBuffer?.filledSeconds() ?: 0.0

        fun getCurrentBufferSeconds(context: Context): Int {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            return prefs.getInt(KEY_BUFFER_SEC, DEFAULT_BUFFER_SEC)
        }

        fun getCurrentSampleRate(context: Context): Int {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            return prefs.getInt(KEY_SAMPLE_RATE, DEFAULT_SAMPLE_RATE)
        }

        fun hasMicPermission(context: Context): Boolean {
            return ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.RECORD_AUDIO,
            ) == PackageManager.PERMISSION_GRANTED
        }

        fun persistConfig(
            context: Context,
            sampleRate: Int,
            bitrateKbps: Int,
            bufferSec: Int,
            quickActionSec: Int,
        ) {
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
                .putInt(KEY_SAMPLE_RATE, sampleRate.coerceIn(8000, 48000))
                .putInt(KEY_BITRATE_KBPS, bitrateKbps.coerceIn(24, 128))
                .putInt(KEY_BUFFER_SEC, bufferSec.coerceIn(10, 600))
                .putInt(KEY_QUICK_ACTION_SEC, quickActionSec.coerceIn(5, 300))
                .apply()
        }
    }
}
