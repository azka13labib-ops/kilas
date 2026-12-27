package id.sela.sela.audio

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Connects Flutter Dart layer with AudioCaptureService via MethodChannel and EventChannel.
 */
class CaptureBridge(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler, AudioCaptureService.EngineListener {

    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)
    private var eventSink: EventChannel.EventSink? = null

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startService" -> {
                val intent = Intent(context, AudioCaptureService::class.java).apply {
                    action = AudioCaptureService.ACTION_START
                }
                ContextCompat.startForegroundService(context, intent)
                result.success(true)
            }
            "stopService" -> {
                val intent = Intent(context, AudioCaptureService::class.java).apply {
                    action = AudioCaptureService.ACTION_STOP
                }
                context.startService(intent)
                result.success(true)
            }
            "saveClip" -> {
                val durationSec = call.argument<Int>("durationSec") ?: 30
                val intent = Intent(context, AudioCaptureService::class.java).apply {
                    action = AudioCaptureService.ACTION_CLIP_CUSTOM
                    putExtra(AudioCaptureService.EXTRA_DURATION_SEC, durationSec)
                }
                context.startService(intent)
                result.success(true)
            }
            "updateConfig" -> {
                val sampleRate = call.argument<Int>("sampleRate") ?: AudioCaptureService.DEFAULT_SAMPLE_RATE
                val bitrate = call.argument<Int>("bitrate") ?: AudioCaptureService.DEFAULT_BITRATE_KBPS
                val bufferSec = call.argument<Int>("bufferSec") ?: AudioCaptureService.DEFAULT_BUFFER_SEC
                val quickActionSec = call.argument<Int>("quickActionSec") ?: AudioCaptureService.DEFAULT_QUICK_ACTION_SEC

                AudioCaptureService.persistConfig(context, sampleRate, bitrate, bufferSec, quickActionSec)

                if (AudioCaptureService.isRunning()) {
                    val intent = Intent(context, AudioCaptureService::class.java).apply {
                        action = AudioCaptureService.ACTION_UPDATE_CONFIG
                        putExtra(AudioCaptureService.EXTRA_SAMPLE_RATE, sampleRate)
                        putExtra(AudioCaptureService.EXTRA_BITRATE_KBPS, bitrate)
                        putExtra(AudioCaptureService.EXTRA_BUFFER_SEC, bufferSec)
                        putExtra(AudioCaptureService.EXTRA_QUICK_ACTION_SEC, quickActionSec)
                    }
                    context.startService(intent)
                }
                result.success(true)
            }
            "getEngineStatus" -> {
                val capacity = AudioCaptureService.getCurrentBufferSeconds(context)
                val filled = AudioCaptureService.getCurrentFilledSeconds()
                val sampleRate = AudioCaptureService.getCurrentSampleRate(context)
                result.success(
                    mapOf(
                        "status" to AudioCaptureService.currentStatus,
                        "isRunning" to AudioCaptureService.isRunning(),
                        "filledSeconds" to filled,
                        "capacitySeconds" to capacity,
                        "sampleRate" to sampleRate,
                    ),
                )
            }
            "openBatterySettings" -> {
                openBatteryOptimizationSettings()
                result.success(true)
            }
            "checkPermissions" -> {
                val micGranted = ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.RECORD_AUDIO,
                ) == PackageManager.PERMISSION_GRANTED
                val notifGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    ContextCompat.checkSelfPermission(
                        context,
                        Manifest.permission.POST_NOTIFICATIONS,
                    ) == PackageManager.PERMISSION_GRANTED
                } else {
                    true
                }
                val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
                val ignoringBattery = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    pm?.isIgnoringBatteryOptimizations(context.packageName) ?: false
                } else {
                    true
                }
                result.success(
                    mapOf(
                        "microphone" to micGranted,
                        "notification" to notifGranted,
                        "ignoringBatteryOptimizations" to ignoringBattery,
                    ),
                )
            }
            "setUiForeground" -> {
                val active = call.argument<Boolean>("foreground") ?: false
                AudioCaptureService.isUiForeground = active
                result.success(true)
            }
            "getClipsDir" -> {
                result.success(AacClipEncoder.getClipsDir(context).absolutePath)
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        AudioCaptureService.listener = this
        // Push immediate snapshot so UI is never stale on attach.
        val capacity = AudioCaptureService.getCurrentBufferSeconds(context)
        val filled = AudioCaptureService.getCurrentFilledSeconds()
        onStatusChanged(AudioCaptureService.currentStatus, filled, capacity, null, null)
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        if (AudioCaptureService.listener === this) {
            AudioCaptureService.listener = null
        }
    }

    override fun onStatusChanged(
        status: String,
        filledSeconds: Double,
        capacitySeconds: Int,
        amplitude: Double?,
        errorMessage: String?,
    ) {
        val payload = mutableMapOf<String, Any>(
            "type" to "status",
            "status" to status,
            "filledSeconds" to filledSeconds,
            "capacitySeconds" to capacitySeconds,
        )
        if (amplitude != null) {
            payload["amplitude"] = amplitude
        }
        if (errorMessage != null) {
            payload["errorMessage"] = errorMessage
        }
        eventSink?.success(payload)
    }

    override fun onAmplitude(amplitude: Double, filledSeconds: Double, capacitySeconds: Int) {
        eventSink?.success(
            mapOf(
                "type" to "amplitude",
                "amplitude" to amplitude,
                "filledSeconds" to filledSeconds,
                "capacitySeconds" to capacitySeconds,
            ),
        )
    }

    override fun onClipSaved(metadata: Map<String, Any>) {
        eventSink?.success(
            mapOf(
                "type" to "clipSaved",
                "clip" to metadata,
            ),
        )
    }

    override fun onError(message: String) {
        eventSink?.success(
            mapOf(
                "type" to "error",
                "message" to message,
            ),
        )
    }

    private fun openBatteryOptimizationSettings() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                }
                context.startActivity(intent)
                return
            }
        } catch (_: Throwable) {
        }
        val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.fromParts("package", context.packageName, null)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK
        }
        context.startActivity(fallback)
    }

    fun dispose() {
        AudioCaptureService.isUiForeground = false
        if (AudioCaptureService.listener === this) {
            AudioCaptureService.listener = null
        }
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        eventSink = null
    }

    companion object {
        const val METHOD_CHANNEL = "id.sela.app/capture"
        const val EVENT_CHANNEL = "id.sela.app/capture_events"
    }
}
