package com.soulstream.app

import android.os.Handler
import android.os.Looper
import com.google.mlkit.common.MlKitException
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.translate.TranslateRemoteModel

/**
 * Process-local acquisition of an English-pair language pack. It is separate
 * from each song's translator and never holds lyric text itself. Callers must
 * detach their waiter on track cancellation/deadline. The SDK may continue
 * the model download after that, as expressly opted in by the user.
 *
 * All state and callbacks are on the main looper. ML Kit's model work runs on
 * its own background executor. No blocking calls or custom network requests.
 */
internal object LyricsModelPreparation {
    const val requestWaitMs = 75_000L
    private const val jobLimitMs = 360_000L
    private const val availabilityPollMs = 8_000L
    private const val availabilityCheckLimitMs = 10_000L
    private val main = Handler(Looper.getMainLooper())

    class Pending : Exception("Language model is still preparing")

    private class Job(val language: String, val model: TranslateRemoteModel) {
        val waiters = linkedMapOf<Long, (Exception?) -> Unit>()
        var checking = false
        var checkGeneration = 0L
        var checkDeadline: Runnable? = null
        var started = false
        var retried = false
        var poll: Runnable? = null
        var retry: Runnable? = null
        var deadline: Runnable? = null
    }

    private val jobs = mutableMapOf<String, Job>()
    private val readyObservers = mutableSetOf<(String) -> Unit>()
    private var sequence = 0L

    fun observeReady(observer: (String) -> Unit): () -> Unit {
        readyObservers.add(observer)
        return { readyObservers.remove(observer) }
    }

    fun acquire(language: String, callback: (Exception?) -> Unit): () -> Unit {
        val id = ++sequence
        // Translation to English needs only the source↔English language
        // package; an English-to-English package is not a valid model.
        val job = jobs[language] ?: Job(language, TranslateRemoteModel.Builder(language).build()).also {
            jobs[language] = it
            val timeout = Runnable { finish(it, Pending()) }
            it.deadline = timeout
            main.postDelayed(timeout, jobLimitMs)
        }
        job.waiters[id] = callback
        checkAvailability(job)
        return { job.waiters.remove(id) }
    }

    private fun active(job: Job) = jobs[job.language] === job

    private fun finish(job: Job, error: Exception?) {
        if (!active(job)) return
        jobs.remove(job.language)
        job.poll?.let { main.removeCallbacks(it) }
        job.checkDeadline?.let { main.removeCallbacks(it) }
        job.retry?.let { main.removeCallbacks(it) }
        job.deadline?.let { main.removeCallbacks(it) }
        val callbacks = job.waiters.values.toList()
        job.waiters.clear()
        for (callback in callbacks) callback(error)
        if (error == null) {
            for (observer in readyObservers.toList()) observer(job.language)
        }
    }

    private fun poll(job: Job) {
        if (!active(job)) return
        job.poll?.let { main.removeCallbacks(it) }
        val next = Runnable { checkAvailability(job) }
        job.poll = next
        main.postDelayed(next, availabilityPollMs)
    }

    private fun checkAvailability(job: Job) {
        if (!active(job) || job.checking) return
        job.checking = true
        val generation = ++job.checkGeneration
        // A missing task callback must not trap model preparation indefinitely.
        val checkTimeout = Runnable {
            if (active(job) && job.checking && generation == job.checkGeneration) {
                job.checking = false
                ++job.checkGeneration
                if (!job.started) download(job) else poll(job)
            }
        }
        job.checkDeadline = checkTimeout
        main.postDelayed(checkTimeout, availabilityCheckLimitMs)
        fun completedCurrentCheck(): Boolean {
            if (!active(job) || generation != job.checkGeneration) return false
            main.removeCallbacks(checkTimeout)
            job.checkDeadline = null
            job.checking = false
            return true
        }
        val task = try {
            RemoteModelManager.getInstance().isModelDownloaded(job.model)
        } catch (_: Exception) {
            if (completedCurrentCheck()) {
                if (!job.started) download(job) else poll(job)
            }
            return
        }
        task
            .addOnSuccessListener { downloaded ->
                if (!completedCurrentCheck()) return@addOnSuccessListener
                if (downloaded) finish(job, null)
                else if (!job.started) download(job)
                else poll(job)
            }
            .addOnFailureListener {
                if (!completedCurrentCheck()) return@addOnFailureListener
                if (!job.started) download(job) else poll(job)
            }
    }

    private fun download(job: Job) {
        if (!active(job)) return
        job.started = true
        val task = try {
            // English Meaning was explicitly enabled by the user; cellular
            // is allowed, no requireWifi() or background retry outside SDK.
            RemoteModelManager.getInstance().download(
                job.model, DownloadConditions.Builder().build()
            )
        } catch (error: Exception) {
            failDownload(job, error)
            return
        }
        // Poll the actual installed-model state as well as listening for the
        // completion callback. A missing/delayed callback cannot reset a
        // healthy acquisition every time a new song opens.
        poll(job)
        task
            .addOnSuccessListener { checkAvailability(job) }
            .addOnFailureListener { failDownload(job, it) }
    }

    private fun failDownload(job: Job, error: Exception) {
        if (!active(job)) return
        val code = (error as? MlKitException)?.errorCode
        if (!job.retried && LyricsLanguagePolicy.canRetryModel(code)) {
            job.retried = true
            val retry = Runnable { download(job) }
            job.retry = retry
            main.postDelayed(retry, 900)
        } else finish(job, error)
    }
}
