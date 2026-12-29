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

/** Local Hindi phonetic preparation for Roman text. It is not a translation
 * model and never changes the displayed lyric or sends text off-device.
 * Conventional spellings are handled first; other words use a bounded
 * phonetic conversion. Ambiguous spellings can still require correction. */
internal object RomanHindiLyrics {
    private val words = Regex("[A-Za-zāīūṛṭḍṇśṣñṃḥ]+", RegexOption.IGNORE_CASE)
    private val devanagari = Regex("[\\u0900-\\u097f]")
    private val markers = setOf(
        "hai", "hain", "hoon", "hun", "tum", "aap", "mera", "meri", "mere",
        "tera", "teri", "tere", "mujhe", "mujhko", "tujhe", "tujhko", "kya",
        "kyun", "kaise", "nahi", "nahin", "raha", "rahi", "rahe", "gaya",
        "gayi", "apna", "apni", "apne", "aaj", "kal", "pyaar", "pyar",
        "dil", "zindagi", "saath", "bhi", "bahut", "acha", "achha", "accha",
        "chahiye", "kabhi", "hamesha", "hoga", "hogi", "honge", "kisi",
        "kaun", "kahan", "yahan", "wahan", "yeh", "woh", "nazar", "yaad",
        "meree", "thee", "thaa", "duaa", "dua", "tha", "thi"
    )
    private val english = setOf("the", "and", "you", "your", "this", "that",
        "is", "am", "it", "they", "she", "he", "of", "in", "for", "from",
        "are", "was", "were", "with", "have", "will", "love", "feel",
        "just", "only", "my", "yourself", "not", "when", "what", "can", "don't")
    private val known = mapOf(
        "aaj" to "आज", "aj" to "आज", "kal" to "कल", "mausam" to "मौसम",
        "achha" to "अच्छा", "accha" to "अच्छा", "acha" to "अच्छा",
        "achhi" to "अच्छी", "acchi" to "अच्छी", "achhe" to "अच्छे",
        "hai" to "है", "hain" to "हैं", "hoon" to "हूँ", "hun" to "हूँ",
        "hu" to "हूँ", "ho" to "हो", "aur" to "और", "main" to "मैं",
        "mai" to "मैं", "mein" to "में", "ghar" to "घर", "ja" to "जा",
        "jaa" to "जा", "raha" to "रहा", "rahi" to "रही", "rahe" to "रहे",
        "gaya" to "गया", "gayi" to "गई", "gaye" to "गए", "tum" to "तुम",
        "tu" to "तू", "too" to "तू", "aap" to "आप", "hum" to "हम",
        "mera" to "मेरा", "meri" to "मेरी", "mere" to "मेरे", "tera" to "तेरा",
        "teri" to "तेरी", "tere" to "तेरे", "mujhe" to "मुझे", "mujhko" to "मुझको",
        "tujhe" to "तुझे", "tujhko" to "तुझको", "kya" to "क्या", "kyun" to "क्यों",
        "kyon" to "क्यों", "kaise" to "कैसे", "nahi" to "नहीं", "nahin" to "नहीं",
        "ne" to "ने", "ko" to "को", "ka" to "का", "ki" to "की", "ke" to "के",
        "se" to "से", "par" to "पर", "pe" to "पे", "ye" to "ये", "yeh" to "यह",
        "wo" to "वो", "woh" to "वह", "apna" to "अपना", "apni" to "अपनी",
        "apne" to "अपने", "pyaar" to "प्यार", "pyar" to "प्यार", "dil" to "दिल",
        "zindagi" to "ज़िंदगी", "saath" to "साथ", "sath" to "साथ",
        "bhi" to "भी", "bahut" to "बहुत", "chahiye" to "चाहिए",
        "kabhi" to "कभी", "hamesha" to "हमेशा", "hoga" to "होगा", "hogi" to "होगी",
        "honge" to "होंगे", "kisi" to "किसी", "kaun" to "कौन", "kahan" to "कहाँ",
        "yahan" to "यहाँ", "wahan" to "वहाँ", "nazar" to "नज़र", "yaad" to "याद",
        "dost" to "दोस्त", "khushi" to "खुशी", "dua" to "दुआ", "duaa" to "दुआ",
        "meree" to "मेरी", "thee" to "थी", "thi" to "थी", "thaa" to "था", "tha" to "था",
        "kyunki" to "क्योंकि", "phir" to "फिर", "fir" to "फिर"
    )
    private val consonants = linkedMapOf(
        "chh" to "छ", "kh" to "ख", "gh" to "घ", "ch" to "च", "jh" to "झ",
        "th" to "थ", "dh" to "ध", "ph" to "फ", "bh" to "भ", "sh" to "श",
        "ng" to "ङ", "ny" to "ञ", "k" to "क", "q" to "क़", "g" to "ग", "c" to "क",
        "j" to "ज", "t" to "त", "ṭ" to "ट", "d" to "द", "ḍ" to "ड",
        "n" to "न", "ṇ" to "ण", "p" to "प", "f" to "फ़", "b" to "ब", "m" to "म",
        "y" to "य", "r" to "र", "l" to "ल", "v" to "व", "w" to "व",
        "s" to "स", "ś" to "श", "ṣ" to "ष", "h" to "ह", "z" to "ज़", "ñ" to "ञ"
    )
    private val vowels = linkedMapOf(
        "aa" to ("आ" to "ा"), "ai" to ("ऐ" to "ै"), "au" to ("औ" to "ौ"),
        "ee" to ("ई" to "ी"), "ii" to ("ई" to "ी"), "oo" to ("ऊ" to "ू"),
        "uu" to ("ऊ" to "ू"), "ā" to ("आ" to "ा"), "ī" to ("ई" to "ी"),
        "ū" to ("ऊ" to "ू"), "a" to ("अ" to ""), "i" to ("इ" to "ि"),
        "u" to ("उ" to "ु"), "e" to ("ए" to "े"), "o" to ("ओ" to "ो"),
        "ṛ" to ("ऋ" to "ृ")
    )
    private fun tokens(text: String) = words.findAll(text.lowercase(java.util.Locale.ROOT))
        .map { it.value }.toList()

    fun hasHindiSignal(lines: List<String>): Boolean {
        val hits = lines.asSequence().flatMap { tokens(it).asSequence() }
            .filter { it in markers }.toSet()
        return hits.size >= 2
    }

    fun clearlyEnglish(line: String): Boolean {
        val terms = tokens(line)
        return terms.none { it in markers } && terms.count { it in english } >= 2
    }

    fun prepare(line: String, romanContext: Boolean): String {
        val terms = tokens(line)
        if (terms.isEmpty() || clearlyEnglish(line)) return line
        if (!romanContext && terms.none { it in markers }) return line
        // In a native-script line preserve unrelated English inserts.
        if (devanagari.containsMatchIn(line)) return words.replace(line) { match ->
            known[match.value.lowercase(java.util.Locale.ROOT)] ?: match.value
        }
        return words.replace(line) { match ->
            val word = match.value.lowercase(java.util.Locale.ROOT)
            known[word] ?: phonetic(word)
        }
    }

    private fun phonetic(word: String): String {
        val output = StringBuilder()
        var index = 0
        var pendingConsonant = false
        while (index < word.length) {
            val vowel = vowels.keys.firstOrNull { word.startsWith(it, index) }
            if (vowel != null) {
                val forms = vowels.getValue(vowel)
                output.append(if (pendingConsonant) {
                    if (vowel == "a" && index + 1 == word.length) "ा" else forms.second
                } else forms.first)
                pendingConsonant = false
                index += vowel.length
                continue
            }
            val consonant = consonants.keys.firstOrNull { word.startsWith(it, index) }
            if (consonant != null) {
                if (pendingConsonant) output.append("्")
                output.append(consonants.getValue(consonant))
                pendingConsonant = true
                index += consonant.length
            } else {
                if (word[index] == 'ṃ') output.append("ं")
                else if (word[index] == 'ḥ') output.append("ः")
                else return word // no invented transliteration for unsupported text
                pendingConsonant = false
                index++
            }
        }
        return output.toString()
    }

    fun looksLikeRomanEcho(original: String, translated: String): Boolean {
        val before = tokens(original)
        val after = tokens(translated)
        val marked = after.filter { it in markers }.toSet()
        val normalized = Regex("[^\\p{L}\\p{M}]+")
        val first = normalized.replace(prepare(original, true), "")
        val second = normalized.replace(prepare(translated, true), "")
        if (first.isNotEmpty() && first == second && first.any { it in '\u0900'..'\u097f' }) return true
        return marked.size >= 2 && marked.any { it in before } &&
            after.count { it in before } * 2 >= after.size
    }
}
