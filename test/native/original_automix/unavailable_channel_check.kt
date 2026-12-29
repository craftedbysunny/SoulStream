package com.soulstream.app.automix

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

private class Reply: MethodChannel.Result {
    var value: Any? = null
    var code: String? = null
    var unsupported = false
    override fun success(value: Any?) { this.value = value }
    override fun error(code: String, message: String?, details: Any?) { this.code = code }
    override fun notImplemented() { unsupported = true }
}
fun main() {
    val worker = OriginalAutoMixChannel(Context(), object: BinaryMessenger {})
    val endpoint = MethodChannel.last
    fun invoke(method: String): Reply {
        return Reply().also { endpoint.handler!!.invoke(MethodCall(method), it) }
    }
    check((invoke("status").value as Map<*, *>)["present"] == false)
    check(invoke("prepare").code == "RUNTIME_UNAVAILABLE")
    check(invoke("downloadModels").code == "RUNTIME_UNAVAILABLE")
    check(invoke("cancelDownload").code == null)
    check(invoke("removeModels").code == null)
    check(invoke("cancel").code == null)
    check(invoke("discard").code == null)
    check(invoke("unexpected").unsupported)
    worker.dispose()
    check(endpoint.handler == null)
    println("Original AutoMix unavailable-channel status, prepare rejection, cancellation and disposal passed.")
}
