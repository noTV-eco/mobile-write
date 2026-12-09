package dev.noemt.noemt_write

import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

/**
 * Forwards stylus hardware buttons that arrive as key events (S Pen and USI
 * styluses: KEYCODE_STYLUS_BUTTON_*) to Dart as `{type: 'button'}`.
 * Side-button presses while the pen hovers or touches are already part of
 * Flutter's pointer events (kPrimaryStylusButton) and handled in Dart.
 */
class MainActivity : FlutterActivity() {
    private var penSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.noemt.write/pen_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    penSink = events
                }

                override fun onCancel(arguments: Any?) {
                    penSink = null
                }
            })
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val sink = penSink
        if (sink != null && isStylusKey(event.keyCode)) {
            if (event.action == KeyEvent.ACTION_UP && event.repeatCount == 0) {
                sink.success(mapOf("type" to "button", "keyCode" to event.keyCode))
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    private fun isStylusKey(code: Int): Boolean = when (code) {
        // KEYCODE_STYLUS_BUTTON_PRIMARY..TAIL (API 34 constants, stable values).
        308, 309, 310, 311 -> true
        else -> false
    }
}
