package id.sela.sela

import id.sela.sela.audio.AudioCaptureService
import id.sela.sela.audio.CaptureBridge
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var captureBridge: CaptureBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        captureBridge = CaptureBridge(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onResume() {
        super.onResume()
        AudioCaptureService.isUiForeground = true
    }

    override fun onPause() {
        AudioCaptureService.isUiForeground = false
        super.onPause()
    }

    override fun onDestroy() {
        captureBridge?.dispose()
        captureBridge = null
        super.onDestroy()
    }
}
