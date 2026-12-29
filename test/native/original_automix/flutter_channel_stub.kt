package io.flutter.plugin.common

interface BinaryMessenger
class MethodCall(val method: String)
class MethodChannel(messenger: BinaryMessenger, name: String) {
    interface Result {
        fun success(value: Any?)
        fun error(code: String, message: String?, details: Any?)
        fun notImplemented()
    }
    init { last = this }
    var handler: ((MethodCall, Result) -> Unit)? = null
        private set
    fun setMethodCallHandler(value: ((MethodCall, Result) -> Unit)?) { handler = value }
    companion object { lateinit var last: MethodChannel }
}
