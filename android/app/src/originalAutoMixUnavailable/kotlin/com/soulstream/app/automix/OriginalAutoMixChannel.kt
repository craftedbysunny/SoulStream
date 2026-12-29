package com.soulstream.app.automix

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Normal builds have no private model/runtime material. Keep the existing
 * AutoMix preference and manual crossfade fallback without loading ONNX/JNI. */
class OriginalAutoMixChannel(context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "com.soulstream.app/original_automix")
    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(mapOf("present" to false, "deviceValidated" to false))
                "cancel", "discard" -> result.success(null)
                "prepare" -> result.error("RUNTIME_UNAVAILABLE", "Private original AutoMix runtime not installed", null)
                else -> result.notImplemented()
            }
        }
    }
    fun dispose() { channel.setMethodCallHandler(null) }
}
