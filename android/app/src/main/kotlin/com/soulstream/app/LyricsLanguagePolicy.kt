package com.soulstream.app

/** Bounded, deterministic language-selection policy, independent of Android/ML Kit.
 * Candidates and text remain inside the local process. Never record lyrics. */
internal object LyricsLanguagePolicy {
    data class Candidate(val tag: String, val confidence: Float)
    data class Selection(val language: String? = null, val error: String? = null)

    fun baseTag(tag: String): String? {
        val base = tag.substringBefore('-').lowercase(java.util.Locale.ROOT)
        return base.takeIf { it != "und" && it.matches(Regex("[a-z]{2,3}")) }
    }

    // ML Kit Language ID truncates inputs to 200 characters. Sample across
    // the song, not only the first chorus or English-language intro.
    fun samples(lines: List<String>): List<String> {
        val chunks = mutableListOf<String>()
        val buffer = StringBuilder()
        fun flush() {
            val value = buffer.toString().trim()
            if (value.count { it.isLetter() } >= 2) chunks.add(value)
            buffer.clear()
        }
        for (line in lines) {
            val text = line.trim()
            if (text.isEmpty()) continue
            for (part in text.split(Regex("\\s+"))) {
                var start = 0
                while (start < part.length) {
                    var end = (start + 180).coerceAtMost(part.length)
                    if (end < part.length && Character.isHighSurrogate(part[end - 1])) end--
                    if (buffer.length + (if (buffer.isEmpty()) 0 else 1) + end - start > 180) flush()
                    if (buffer.isNotEmpty()) buffer.append(' ')
                    buffer.append(part, start, end)
                    start = end
                }
            }
        }
        flush()
        val unique = chunks.distinct()
        if (unique.size <= 6) return unique
        return (0..5).map { unique[it * (unique.size - 1) / 5] }.distinct()
    }

    fun select(samples: List<List<Candidate>>, supported: Set<String>): Selection {
        if (samples.isEmpty()) return Selection(error = "UNKNOWN_LANGUAGE")
        val scores = mutableMapOf<String, Double>()
        val strong = mutableMapOf<String, Int>()
        for (sample in samples) {
            // hi-Latn and hi are separate ML Kit hypotheses for the same
            // language. Keep the strongest rather than double-counting.
            val unique = mutableMapOf<String, Float>()
            for (candidate in sample) {
                val tag = baseTag(candidate.tag) ?: continue
                if (!candidate.confidence.isFinite() || candidate.confidence !in 0f..1f) continue
                unique[tag] = maxOf(unique[tag] ?: 0f, candidate.confidence)
            }
            for ((tag, confidence) in unique) {
                scores[tag] = (scores[tag] ?: 0.0) + confidence
                if (confidence >= .65f) strong[tag] = (strong[tag] ?: 0) + 1
            }
        }
        val ranked = scores.entries.sortedWith(compareByDescending<Map.Entry<String, Double>> { it.value }.thenBy { it.key })
        val leader = ranked.firstOrNull() ?: return Selection(error = "UNKNOWN_LANGUAGE")
        val average = leader.value / samples.size
        val margin = (leader.value - (ranked.getOrNull(1)?.value ?: 0.0)) / samples.size
        // Weak romanized or mixed evidence is uncertain, not English.
        if (average < .40 || margin < .10) return Selection(error = "AMBIGUOUS_LANGUAGE")
        if (leader.key == "en" && strong.any { (tag, count) -> tag != "en" && count > 0 }) {
            return Selection(error = "AMBIGUOUS_LANGUAGE")
        }
        if (leader.key !in supported) return Selection(language = leader.key, error = "UNSUPPORTED_LANGUAGE")
        return Selection(language = leader.key)
    }

    // A single automatic retry for transport/transient model failures only.
    // Values are the documented MlKitException constants; no string matching.
    fun canRetryModel(code: Int?): Boolean = code in setOf(4, 5, 10, 14, 17)
}
