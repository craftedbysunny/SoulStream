package com.soulstream.app

fun main() {
    val supported = setOf("en", "hi", "ru", "ta", "te")
    fun c(tag: String, score: Float = .9f) = LyricsLanguagePolicy.Candidate(tag, score)

    // Only synthetic language-identification outputs, not ML inference claims.
    for ((tag, base) in listOf(
        "en" to "en", "hi" to "hi", "hi-Latn" to "hi",
        "ru" to "ru", "ta" to "ta", "te" to "te"
    )) {
        check(LyricsLanguagePolicy.select(listOf(listOf(c(tag))), supported).language == base)
    }
    // A short English intro isn't the song's language.
    check(LyricsLanguagePolicy.select(listOf(listOf(c("en")),
        listOf(c("hi")), listOf(c("hi-Latn")), listOf(c("hi"))), supported).language == "hi")
    // Don't claim English if another sample strongly supports another language.
    check(LyricsLanguagePolicy.select(listOf(listOf(c("en")),
        listOf(c("en")), listOf(c("en")), listOf(c("hi"))), supported).error == "AMBIGUOUS_LANGUAGE")
    check(LyricsLanguagePolicy.select(listOf(listOf(c("en", .52f), c("hi-Latn", .48f))),
        supported).error == "AMBIGUOUS_LANGUAGE")
    check(LyricsLanguagePolicy.select(listOf(listOf(c("und"))),
        supported).error == "UNKNOWN_LANGUAGE")
    check(LyricsLanguagePolicy.select(listOf(listOf(c("xx"), c("hi", .25f))),
        supported).error == "UNSUPPORTED_LANGUAGE")
    check(LyricsLanguagePolicy.select(listOf(listOf(c("hi-Latn", .3f), c("hi", .25f))),
        supported).error == "AMBIGUOUS_LANGUAGE")
    val sentences = listOf("The first synthetic sentence.", "आज धूप है।".repeat(31),
        "Сегодня светит солнце.".repeat(80), "இன்று சூரியன் ஒளிர்கிறது.",
        "ఈ రోజు సూర్యుడు ప్రకాశిస్తున్నాడు.", "The final synthetic sentence.")
    val samples = LyricsLanguagePolicy.samples(sentences)
    check(samples.size in 2..6)
    check(samples.all { it.length <= 180 && it.isNotBlank() })
    check(samples.first().startsWith("The first"))
    check(samples.last().contains("final synthetic sentence"))
    check(LyricsLanguagePolicy.canRetryModel(17))
    check(LyricsLanguagePolicy.canRetryModel(14))
    check(!LyricsLanguagePolicy.canRetryModel(101))
    check(!LyricsLanguagePolicy.canRetryModel(7))
    check(!LyricsLanguagePolicy.canRetryModel(null))
    // Original diagnostic sentences only; verify local preparation, not ML output.
    val roman = "Aaj mausam achha hai aur main ghar ja raha hoon."
    check(RomanHindiLyrics.hasHindiSignal(listOf(roman)))
    check(!RomanHindiLyrics.hasHindiSignal(listOf("The weather is warm and you are going home.")))
    check(RomanHindiLyrics.prepare(roman, true) == "आज मौसम अच्छा है और मैं घर जा रहा हूँ.")
    check(RomanHindiLyrics.prepare("Tum mere dost ho", true) == "तुम मेरे दोस्त हो")
    check(RomanHindiLyrics.prepare("The weather is lovely", true) == "The weather is lovely")
    check(RomanHindiLyrics.prepare("आज धूप है।", false) == "आज धूप है।")
    check(RomanHindiLyrics.looksLikeRomanEcho(roman, "Aaj Mausam Achha Hai Aur Main Ghar Ja Raha Hoon"))
    check(!RomanHindiLyrics.looksLikeRomanEcho(roman, "Today the weather is good and I am going home."))
    println("Lyrics language selection and retry policy: all synthetic checks passed.")
}
