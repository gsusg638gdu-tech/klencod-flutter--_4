طpackage com.hymnex.empires

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
  private val channelName = "hymnex/local_llm"

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
      .setMethodCallHandler { call, result ->
        when (call.method) {
          "generate" -> {
            // Hook real on-device GGUF/MediaPipe/ONNX runtime here; return null to trigger Dart fallback.
            result.success(null)
          }
          "status" -> {
            result.success(mapOf("loaded" to false, "backend" to "local_fallback"))
          }
          else -> result.notImplemented()
        }
      }
  }
}