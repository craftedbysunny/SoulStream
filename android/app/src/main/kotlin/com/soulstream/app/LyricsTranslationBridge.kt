package com.soulstream.app

import android.os.Handler
import android.os.Looper
import com.google.mlkit.common.MlKitException
import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.languageid.LanguageIdentificationOptions
import com.google.mlkit.nl.languageid.LanguageIdentifier
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Opt-in on-device English translation. No HTTP requests carrying lyric text,
 * keys, logs or persistent copies. Only the ML Kit model downloads may use
 * the network, including cellular data. Cancellation suppresses subsequent
 * inference/UI callbacks; ML Kit itself may finish an in-flight download.
 */
class LyricsTranslationBridge(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "com.soulstream.app/lyrics_translation")
    private val main = Handler(Looper.getMainLooper())
    private class Request(val result: MethodChannel.Result, val lines: List<String>,
                          val id: Number?) {
        var identifier: LanguageIdentifier? = null
        var translator: Translator? = null
        var source: String? = null
        var stage = "detecting"
        var finished = false
        var deadline: Runnable? = null
        var detachModel: (() -> Unit)? = null
        var recoveredModel = false
        var preparedLines = lines
    }
    private var current: Request? = null
    private val stopObservingModels = LyricsModelPreparation.observeReady { source ->
        // Language only, never the lyrics or an old request.
        channel.invokeMethod("translationModelReady", mapOf("sourceLanguage" to source))
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "cancel" -> {
                    cancel()
                    result.success(null)
                }
                "translateLines" -> {
                    val raw = call.argument<List<*>>("lines")
                    val requestedSource = call.argument<String>("sourceLanguage")
                    if (raw == null || raw.isEmpty() || raw.size > 400 ||
                        raw.any { it !is String || it.isBlank() || it.length > 512 }) {
                        result.error("INVALID", "Unsupported lyric length", mapOf("stage" to "validating"))
                    } else {
                        val lines = raw.filterIsInstance<String>()
                        if (lines.sumOf { it.length } > 32000) {
                            result.error("INVALID", "Unsupported lyric length", mapOf("stage" to "validating"))
                        } else {
                            translate(lines, result, call.argument<Number>("requestId"), requestedSource)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun finish(request: Request, value: Map<String, Any>? = null,
                       error: String? = null, exception: Exception? = null) {
        if (request.finished) return
        request.finished = true
        if (current === request) current = null
        request.deadline?.let { main.removeCallbacks(it) }
        request.detachModel?.invoke()
        request.detachModel = null
        runCatching { request.identifier?.close() }
        runCatching { request.translator?.close() }
        if (error != null) {
            // Never expose native exception messages: they could contain
            // source text. Codes and a validated language tag are sufficient.
            val details = mutableMapOf<String, Any>("stage" to request.stage)
            request.source?.let { details["sourceLanguage"] = it }
            (exception as? MlKitException)?.let { details["nativeCode"] = it.errorCode }
            request.result.error(error, "Local lyrics translation unavailable", details)
        } else request.result.success(value)
    }

    private fun isCurrent(request: Request) = current === request && !request.finished

    private fun cancel() {
        current?.let { finish(it, error = "CANCELLED") }
    }

    private fun progress(request: Request, stage: String, done: Int? = null) {
        if (!isCurrent(request)) return
        request.stage = stage
        val id = request.id ?: return // legacy Dart clients don't receive progress
        val data = mutableMapOf<String, Any>("requestId" to id, "stage" to stage)
        request.source?.let { data["sourceLanguage"] = it }
        done?.let { data["completed"] = it; data["total"] = request.lines.size }
        channel.invokeMethod("translationProgress", data)
    }

    private fun translate(lines: List<String>, result: MethodChannel.Result,
                          id: Number?, requestedSource: String?) {
        cancel()
        val request = Request(result, lines, id)
        current = request
        progress(request, "detecting")
        val detectionDeadline = Runnable {
            if (isCurrent(request)) finish(request, error = "LANGUAGE_ID_FAILED")
        }
        request.deadline = detectionDeadline
        main.postDelayed(detectionDeadline, 20_000L)
        if (requestedSource != null) {
            val source = LyricsLanguagePolicy.baseTag(requestedSource)
            if (source == null || source !in TranslateLanguage.getAllLanguages()) {
                finish(request, error = "UNSUPPORTED_LANGUAGE")
                return
            }
            beginTranslation(request, source, romanContext = source == "hi")
            return
        }
        val samples = LyricsLanguagePolicy.samples(lines)
        try {
            request.identifier = LanguageIdentification.getClient(
                LanguageIdentificationOptions.Builder().setConfidenceThreshold(.15f).build()
            )
            identifyNext(request, samples, 0, mutableListOf())
        } catch (error: Exception) {
            finish(request, error = "LANGUAGE_ID_FAILED", exception = error)
        }
    }

    private fun identifyNext(request: Request, samples: List<String>, index: Int,
                             candidates: MutableList<List<LyricsLanguagePolicy.Candidate>>) {
        if (!isCurrent(request)) return
        if (index == samples.size) {
            val supported = TranslateLanguage.getAllLanguages().toSet()
            val selection = LyricsLanguagePolicy.select(candidates, supported)
            val romanSignal = RomanHindiLyrics.hasHindiSignal(request.lines)
            val latinHindi = candidates.flatten().any {
                it.tag.startsWith("hi-Latn", ignoreCase = true) && it.confidence >= .30f
            }
            // A Roman-Hindi song can be mislabeled English or ambiguous by
            // language ID. Require corroborating Hindi words before correction.
            if ("hi" in supported && romanSignal &&
                (selection.language in setOf("hi", "en", null))) {
                beginTranslation(request, "hi", romanContext = true)
                return
            }
            request.source = selection.language
            val error = selection.error
            if (error != null) finish(request, error = error)
            else beginTranslation(request, selection.language ?: return finish(request, error = "UNKNOWN_LANGUAGE"),
                romanContext = latinHindi || romanSignal)
            return
        }
        val identifier = request.identifier ?: return finish(request, error = "LANGUAGE_ID_FAILED")
        val task = try {
            identifier.identifyPossibleLanguages(samples[index])
        } catch (error: Exception) {
            return finish(request, error = "LANGUAGE_ID_FAILED", exception = error)
        }
        task
            .addOnSuccessListener { languages ->
                if (!isCurrent(request)) return@addOnSuccessListener
                candidates.add(languages.map { LyricsLanguagePolicy.Candidate(it.languageTag, it.confidence) })
                identifyNext(request, samples, index + 1, candidates)
            }
            .addOnFailureListener { finish(request, error = "LANGUAGE_ID_FAILED", exception = it) }
    }

    private fun beginTranslation(request: Request, source: String,
                                 romanContext: Boolean = false) {
        if (!isCurrent(request)) return
        request.source = source
        if (source == TranslateLanguage.ENGLISH) {
            finish(request, mapOf("status" to "alreadyEnglish", "sourceLanguage" to source))
            return
        }
        if (source == "hi") {
            request.preparedLines = request.lines.map { RomanHindiLyrics.prepare(it, romanContext) }
        }
        prepareModel(request, source)
    }

    private fun prepareModel(request: Request, source: String) {
        if (!isCurrent(request)) return
        request.identifier?.let { runCatching { it.close() } }
        request.identifier = null
        request.deadline?.let { main.removeCallbacks(it) }
        progress(request, "downloadingModel")
        val deadline = Runnable {
            if (isCurrent(request)) finish(request, error = "MODEL_PENDING")
        }
        request.deadline = deadline
        main.postDelayed(deadline, LyricsModelPreparation.requestWaitMs)
        try {
            request.detachModel = LyricsModelPreparation.acquire(source) { error ->
                if (!isCurrent(request)) return@acquire
                request.deadline?.let { main.removeCallbacks(it) }
                request.deadline = null
                request.detachModel = null
                if (error != null) {
                    finish(request, error = if (error is LyricsModelPreparation.Pending)
                        "MODEL_PENDING" else "MODEL_UNAVAILABLE", exception = error)
                    return@acquire
                }
                try {
                    // A local source↔English model is verified available.
                    // The per-song translator is created only now.
                    val options = TranslatorOptions.Builder()
                        .setSourceLanguage(source).setTargetLanguage(TranslateLanguage.ENGLISH).build()
                    request.translator = Translation.getClient(options)
                    progress(request, "translating", 0)
                    val inferenceDeadline = Runnable {
                        if (isCurrent(request)) finish(request, error = "TIMEOUT")
                    }
                    request.deadline = inferenceDeadline
                    main.postDelayed(inferenceDeadline, 120_000L)
                    translateNext(request, 0, mutableListOf())
                } catch (failure: Exception) {
                    finish(request, error = "INFERENCE_FAILED", exception = failure)
                }
            }
        } catch (error: Exception) {
            finish(request, error = "MODEL_UNAVAILABLE", exception = error)
        }
    }

    private fun translateNext(request: Request, index: Int, output: MutableList<String>) {
        if (!isCurrent(request)) return
        if (index == request.lines.size) {
            finish(request, mapOf("status" to "ok", "lines" to output.toList(),
                "sourceLanguage" to (request.source ?: "")))
            return
        }
        if (request.source == "hi" && request.preparedLines[index] == request.lines[index] &&
            RomanHindiLyrics.clearlyEnglish(request.lines[index])) {
            // Already-English inserts do not need a duplicated subtitle.
            output.add(request.lines[index])
            translateNext(request, index + 1, output)
            return
        }
        val translator = request.translator ?: return finish(request, error = "UNAVAILABLE")
        val task = try {
            translator.translate(request.preparedLines[index])
        } catch (error: Exception) {
            return finish(request, error = "INFERENCE_FAILED", exception = error)
        }
        task
            .addOnSuccessListener { translated ->
                if (!isCurrent(request)) return@addOnSuccessListener
                if (translated.isBlank()) finish(request, error = "EMPTY")
                else {
                    // Reject a partially reformatted Hindi echo instead of
                    // showing it as English. The Dart layer drops unchanged text.
                    output.add(if (request.source == "hi" &&
                        RomanHindiLyrics.looksLikeRomanEcho(request.lines[index], translated))
                        request.lines[index] else translated)
                    // Reduce needless player rebuilds: status at first line
                    // and each group of eight; no text crosses progress channel.
                    if (index == 0 || (index + 1) % 8 == 0) progress(request, "translating", index + 1)
                    translateNext(request, index + 1, output)
                }
            }
            .addOnFailureListener { error ->
                if (!isCurrent(request)) return@addOnFailureListener
                // A pack can be evicted after a successful availability check.
                // Reacquire once; do not retry inference indefinitely.
                val code = (error as? MlKitException)?.errorCode
                val source = request.source
                if (code == MlKitException.NOT_FOUND && !request.recoveredModel && source != null) {
                    request.recoveredModel = true
                    runCatching { request.translator?.close() }
                    request.translator = null
                    prepareModel(request, source)
                } else finish(request, error = "INFERENCE_FAILED", exception = error)
            }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        cancel()
        stopObservingModels()
    }
}
