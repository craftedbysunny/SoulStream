import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'lyrics_service.dart';

/// Release gate: turn on only with the official Google Translate attribution
/// asset bundled in pubspec.yaml and the corresponding branding review.
const localLyricsTranslationReady = bool.fromEnvironment(
  'SOULSTREAM_LYRICS_LOCAL_TRANSLATION_READY',
);

enum LyricsMeaningStatus { idle, loading, ready, alreadyEnglish, unavailable }

// Translation targets English; text in another script must never be shown as
// an English meaning. Latin script alone is not proof of semantic accuracy.
final _meaningLetter = RegExp(r'\p{L}', unicode: true);
final _latinMeaningLetter = RegExp(r'^[A-Za-z\u00C0-\u024F\u1E00-\u1EFF]$');
bool _englishScript(String text) {
  final letters = _meaningLetter.allMatches(text);
  return letters.isNotEmpty && letters.every((m) => _latinMeaningLetter.hasMatch(m.group(0)!));
}

/// Formatting changes are not translation. In particular ML Kit can return
/// title-cased Romanized Hindi when the Hindi model cannot interpret Latin
/// input. Ignore only case, whitespace and punctuation, preserving letters,
/// combining marks and numbers. This is a rejection check, not proof that
/// changed output is semantically correct English.
final _translationFormatting = RegExp(r'[\s\p{P}]+', unicode: true);
bool _sameTranslationContent(String source, String output) =>
    source.toLowerCase().replaceAll(_translationFormatting, '') ==
    output.toLowerCase().replaceAll(_translationFormatting, '');

/// Explicit correction options offered by the lyrics UI. These exact codes are
/// present in the bundled ML Kit Translate 17.0.3 SDK. Russian and English
/// retain their previously available source correction; the Indian languages
/// are the diagnostic priority. No unsupported scripts are inferred from tags.
const lyricsSourceLanguageChoices = <String, String>{
  'hi': 'Hindi',
  'ta': 'Tamil',
  'te': 'Telugu',
  'bn': 'Bengali',
  'mr': 'Marathi',
  'gu': 'Gujarati',
  'kn': 'Kannada',
  'ur': 'Urdu',
  'ru': 'Russian',
  'en': 'English',
};

/// Fixed, original everyday text only. Each selection runs one request and
/// may download one language pack; no song content or bulk acquisition.
enum LyricsDiagnosticSample {
  hindi(
      'Hindi (native script)', 'hi', 'आज मौसम अच्छा है और मैं घर जा रहा हूँ।'),
  romanizedHindi('Hindi (Romanized)', 'hi',
      'Aaj mausam achha hai aur main ghar ja raha hoon.'),
  tamil('Tamil', 'ta',
      'இன்று வானிலை நன்றாக இருக்கிறது. நான் வீட்டிற்குச் செல்கிறேன்.'),
  telugu('Telugu', 'te', 'ఈ రోజు వాతావరణం బాగుంది. నేను ఇంటికి వెళ్తున్నాను.'),
  bengali('Bengali', 'bn', 'আজ আবহাওয়া ভালো। আমি বাড়ি যাচ্ছি।'),
  marathi('Marathi', 'mr', 'आज हवामान छान आहे. मी घरी जात आहे.'),
  gujarati('Gujarati', 'gu', 'આજે હવામાન સારું છે. હું ઘરે જઈ રહ્યો છું.'),
  kannada(
      'Kannada', 'kn', 'ಇಂದು ಹವಾಮಾನ ಚೆನ್ನಾಗಿದೆ. ನಾನು ಮನೆಗೆ ಹೋಗುತ್ತಿದ್ದೇನೆ.'),
  urdu('Urdu (native script)', 'ur', 'آج موسم اچھا ہے اور میں گھر جا رہا ہوں۔');

  const LyricsDiagnosticSample(this.label, this.language, this.text);
  final String label;
  final String language;
  final String text;
}

typedef LocalLyricsTranslator = Future<Map<Object?, Object?>> Function(
    List<String> lines);

/// Actionable, privacy-safe diagnostics. No source text or native exception
/// messages are included. The optional code is the documented ML Kit enum.
class LyricsMeaningFailure {
  const LyricsMeaningFailure(this.code, this.message,
      {this.canRetry = true, this.stage, this.nativeCode, this.sourceLanguage});

  final String code;
  final String message;
  final bool canRetry;
  final String? stage;
  final int? nativeCode;
  final String? sourceLanguage;
}

/// Original lyric lines stay indexed by their actual source text. The
/// translated display lines never change a LyricLine or its timestamps.
/// Only one song's results are active; stale results cannot cross tracks.
/// No remote translation service, keys, logs or persistent translation text.
class LyricsMeaningService extends ChangeNotifier {
  LyricsMeaningService(
      {LocalLyricsTranslator? translate, VoidCallback? cancel, bool? supported})
      : _translate = translate,
        _cancel = cancel ?? _cancelNative,
        supported = supported ??
            (localLyricsTranslationReady &&
                !kIsWeb &&
                defaultTargetPlatform == TargetPlatform.android) {
    if (this.supported && _translate == null) {
      _channel.setMethodCallHandler(_nativeProgress);
    }
  }

  static final instance = LyricsMeaningService();
  static const _channel =
      MethodChannel('com.soulstream.app/lyrics_translation');
  final bool supported;
  final LocalLyricsTranslator? _translate;
  final VoidCallback _cancel;
  LyricsResult? _result;
  LyricsMeaningStatus _status = LyricsMeaningStatus.idle;
  LyricsMeaningFailure? _failure;
  String? _stage;
  String? _sourceLanguage;
  int _completed = 0;
  int _total = 0;
  Map<String, String> _meanings = const {};
  int _revision = 0;
  int _selfTestRevision = 0;
  int? _selfTestTicket;
  String _selfTestStage = 'Not run';
  String? _selfTestLanguage;
  String? _selfTestResult;
  int? _selfTestNativeCode;

  bool get selfTestRunning => _selfTestTicket != null;
  bool get canRunSelfTest =>
      supported &&
      _translate == null &&
      !selfTestRunning &&
      _status != LyricsMeaningStatus.loading;
  String? _selfTestSample;
  bool _selfTestForced = false;

  String get selfTestSummary => [
        if (_selfTestSample != null) ...[
          'Sample: $_selfTestSample',
          'Mode: ${_selfTestForced ? 'Explicit source (detection bypassed)' : 'Auto-detect'}',
        ],
        'Stage: $_selfTestStage',
        if (_selfTestLanguage != null)
          '${_selfTestForced ? 'Source model' : 'Detected language'}: $_selfTestLanguage',
        if (_selfTestResult != null) 'Result: $_selfTestResult',
        if (_selfTestNativeCode != null) 'ML Kit code: $_selfTestNativeCode',
      ].join('\n');

  /// Explicit synthetic diagnostic: same native bridge and cellular model
  /// preparation, no user lyrics, cache, or persistent data. Real song work
  /// takes priority; self-test cannot cancel an already loading song.
  Future<void> runHindiSelfTest() =>
      runDiagnosticSample(LyricsDiagnosticSample.hindi);

  Future<void> runRomanizedHindiSelfTest() =>
      runDiagnosticSample(LyricsDiagnosticSample.romanizedHindi);

  Future<void> runUrduSelfTest() =>
      runDiagnosticSample(LyricsDiagnosticSample.urdu);

  Future<void> runDiagnosticSample(LyricsDiagnosticSample selection,
      {bool forceSource = false}) async {
    final sample = selection.text;
    final expectedLanguage = selection.language;
    if (!canRunSelfTest) return;
    final ticket = -(++_selfTestRevision);
    _selfTestTicket = ticket;
    _selfTestStage =
        forceSource ? 'Selected source; preparing model' : 'detecting';
    _selfTestSample = selection.label;
    _selfTestForced = forceSource;
    _selfTestLanguage = forceSource ? expectedLanguage : null;
    _selfTestResult = null;
    _selfTestNativeCode = null;
    notifyListeners();
    try {
      final result = await _translateNative(
              [sample], ticket, forceSource ? expectedLanguage : null)
          .timeout(const Duration(minutes: 5));
      if (_selfTestTicket != ticket) return;
      _selfTestLanguage =
          _safeLanguage(result['sourceLanguage']) ?? _selfTestLanguage;
      final lines = result['lines'];
      if (result['status'] == 'alreadyEnglish') {
        _selfTestStage =
            'Already English classification — no inference (unexpected for this sample)';
      } else if (_selfTestLanguage != null &&
          _selfTestLanguage != expectedLanguage) {
        _selfTestStage = 'Failed: UNEXPECTED_LANGUAGE';
      } else if (result['status'] == 'ok' &&
          _selfTestLanguage == expectedLanguage &&
          lines is List &&
          lines.length == 1 &&
          lines.first is String &&
          (lines.first as String).trim().isNotEmpty) {
        final output = (lines.first as String).trim();
        if (_sameTranslationContent(sample, output)) {
          _selfTestStage = selection == LyricsDiagnosticSample.romanizedHindi
              ? 'Failed: UNCHANGED — Roman Hindi was reformatted, not translated'
              : 'Failed: UNCHANGED — no English meaning';
        } else if (!_englishScript(output)) {
          _selfTestStage = 'Failed: NON_ENGLISH — no English meaning';
        } else {
          _selfTestStage = 'Inference returned (review wording)';
          _selfTestResult = output;
        }
      } else {
        _selfTestStage = 'Failed: UNEXPECTED_RESULT';
      }
    } on PlatformException catch (error) {
      if (_selfTestTicket != ticket) return;
      final details = error.details;
      if (details is Map) {
        _selfTestLanguage =
            _safeLanguage(details['sourceLanguage']) ?? _selfTestLanguage;
        final native = details['nativeCode'];
        if (native is int) _selfTestNativeCode = native;
        _selfTestStage = _safeStage(details['stage']) ?? _selfTestStage;
      }
      final safeCode = const {
        'UNKNOWN_LANGUAGE',
        'AMBIGUOUS_LANGUAGE',
        'UNSUPPORTED_LANGUAGE',
        'LANGUAGE_ID_FAILED',
        'MODEL_PENDING',
        'MODEL_UNAVAILABLE',
        'TIMEOUT',
        'INFERENCE_FAILED',
        'EMPTY',
        'UNAVAILABLE',
        'CANCELLED',
        'INVALID'
      }.contains(error.code)
          ? error.code
          : 'TRANSLATION_FAILED';
      _selfTestStage = '$_selfTestStage — $safeCode';
    } on TimeoutException {
      if (_selfTestTicket != ticket) return;
      _cancel();
      _selfTestStage = '$_selfTestStage — TIMEOUT';
    } catch (_) {
      if (_selfTestTicket != ticket) return;
      _selfTestStage = 'TRANSLATION_FAILED';
    } finally {
      if (_selfTestTicket == ticket) {
        _selfTestTicket = null;
        notifyListeners();
      }
    }
  }

  void _cancelSelfTest() {
    if (!selfTestRunning) return;
    _selfTestTicket = null;
    _selfTestStage = 'Cancelled for song translation';
    _cancel();
  }

  void clearSelfTest() {
    if (selfTestRunning) return;
    _selfTestStage = 'Not run';
    _selfTestSample = null;
    _selfTestForced = false;
    _selfTestLanguage = _selfTestResult = null;
    _selfTestNativeCode = null;
    notifyListeners();
  }

  bool _enabled = false;
  bool _backgroundResumeUsed = false;
  // Small in-memory cache only; cleared when the listener disables the feature.
  final _cache = <String, Map<String, String>>{};

  static Future<Map<Object?, Object?>> _translateNative(
          List<String> lines, int ticket, String? sourceLanguage) async =>
      await _channel.invokeMapMethod<Object?, Object?>('translateLines', {
        'lines': lines,
        'requestId': ticket,
        if (sourceLanguage != null) 'sourceLanguage': sourceLanguage,
      }) ??
      const {};

  static void _cancelNative() {
    unawaited(_channel.invokeMethod<void>('cancel').catchError((Object _) {}));
  }

  static String? _safeLanguage(Object? raw) {
    if (raw is! String || !RegExp(r'^[a-z]{2,3}$').hasMatch(raw)) return null;
    return raw;
  }

  static String? _safeStage(Object? raw) => raw is String &&
          const {
            'validating',
            'detecting',
            'downloadingModel',
            'retryingModel',
            'translating'
          }.contains(raw)
      ? raw
      : null;

  Future<void> _nativeProgress(MethodCall call) async {
    final raw = call.arguments;
    if (call.method == 'translationProgress' &&
        raw is Map &&
        selfTestRunning &&
        raw['requestId'] == _selfTestTicket) {
      final stage = _safeStage(raw['stage']);
      if (stage != null) _selfTestStage = stage;
      _selfTestLanguage =
          _safeLanguage(raw['sourceLanguage']) ?? _selfTestLanguage;
      notifyListeners();
      return;
    }
    if (call.method == 'translationModelReady' && raw is Map) {
      final source = _safeLanguage(raw['sourceLanguage']);
      final result = _result;
      // A completed language pack may resume only the exact current opted-in
      // request that had given up waiting on that same pack, once. No stale
      // lyrics or downloads are resurrected after a track switch or opt-out.
      if (!_backgroundResumeUsed &&
          _enabled &&
          result != null &&
          source != null &&
          _status == LyricsMeaningStatus.unavailable &&
          _failure?.code == 'MODEL_PENDING' &&
          _failure?.sourceLanguage == source) {
        _backgroundResumeUsed = true;
        _start(result, true, sourceLanguage: source);
      }
      return;
    }
    if (call.method != 'translationProgress' ||
        raw is! Map ||
        raw['requestId'] != _revision ||
        _status != LyricsMeaningStatus.loading) {
      return;
    }
    final stage = _safeStage(raw['stage']);
    if (stage == null) return;
    final source = _safeLanguage(raw['sourceLanguage']);
    if (source != null) _sourceLanguage = source;
    _stage = stage;
    final done = raw['completed'];
    final total = raw['total'];
    if (done is int &&
        total is int &&
        total <= 400 &&
        done >= 0 &&
        done <= total) {
      _completed = done;
      _total = total;
    }
    notifyListeners();
  }

  LyricsMeaningStatus statusFor(LyricsResult result) =>
      identical(_result, result) ? _status : LyricsMeaningStatus.idle;

  /// Reserve a single small subtitle only for potentially translated source
  /// text. Confirmed English, unavailable or instrumental text has no slot;
  /// the preference remains enabled for the next recording.
  bool subtitleSlotFor(LyricsResult result) =>
      supported &&
      !result.isEmpty &&
      !result.verifiedInstrumentalTrack &&
      statusFor(result) != LyricsMeaningStatus.alreadyEnglish &&
      statusFor(result) != LyricsMeaningStatus.unavailable;

  LyricsMeaningFailure? failureFor(LyricsResult result) =>
      identical(_result, result) ? _failure : null;

  /// A mistaken language identification is recoverable; including the
  /// already-English state is important for Romanized and mixed-script text.
  /// The source correction remains explicit, transient and track-scoped.
  bool canChooseSourceLanguage(LyricsResult result) {
    if (!supported || !_enabled || !identical(_result, result)) return false;
    if (_status == LyricsMeaningStatus.alreadyEnglish) return true;
    if (_status != LyricsMeaningStatus.unavailable) return false;
    return const {
      'UNKNOWN_LANGUAGE',
      'AMBIGUOUS_LANGUAGE',
      'LANGUAGE_ID_FAILED',
      'UNSUPPORTED_LANGUAGE',
      'UNCHANGED',
      'EMPTY',
      'INFERENCE_FAILED',
      'UNAVAILABLE',
      'TRANSLATION_FAILED',
      'MODEL_UNAVAILABLE',
      'MODEL_PENDING',
      'TIMEOUT',
    }.contains(_failure?.code);
  }

  /// Exact status for the current track. Safe for direct display.
  String statusMessageFor(LyricsResult result) {
    switch (statusFor(result)) {
      case LyricsMeaningStatus.loading:
        switch (_stage) {
          case 'downloadingModel':
            return 'Preparing the on-device language model…';
          case 'retryingModel':
            return 'Retrying the language model download…';
          case 'translating':
            return _total > 0
                ? 'Translating on this device… $_completed/$_total'
                : 'Translating on this device…';
          default:
            return 'Detecting the lyrics language…';
        }
      case LyricsMeaningStatus.alreadyEnglish:
        return 'Lyrics are already in English.';
      case LyricsMeaningStatus.unavailable:
        return _failure?.message ?? 'English meaning is unavailable.';
      case LyricsMeaningStatus.ready:
        return 'English meaning';
      case LyricsMeaningStatus.idle:
        return '';
    }
  }

  String? meaningFor(LyricsResult result, String original) =>
      identical(_result, result) ? _meanings[original.trim()] : null;

  void use(LyricsResult result, bool enabled) {
    if (identical(_result, result) && enabled == _enabled) return;
    _backgroundResumeUsed = false;
    _start(result, enabled);
  }

  void _resetStatus() {
    _meanings = const {};
    _status = LyricsMeaningStatus.idle;
    _failure = null;
    _stage = null;
    _sourceLanguage = null;
    _completed = 0;
    _total = 0;
  }

  void _unavailable(String code,
      {int? nativeCode, bool romanizedHindi = false}) {
    _status = LyricsMeaningStatus.unavailable;
    final stage = _stage;
    final source = _sourceLanguage;
    // Do not display platform error strings. Only this fixed allowlist is
    // exposed, and only a numeric, documented code for diagnostics.
    final (safeCode, message, canRetry) = switch (code) {
      'UNSUPPORTED_BUILD' => (
          code,
          'English meaning is unavailable in this build.',
          false
        ),
      'INVALID' => (
          code,
          'These lyrics are too long for on-device translation.',
          false
        ),
      'UNKNOWN_LANGUAGE' || 'AMBIGUOUS_LANGUAGE' => (
          code,
          'The source language is uncertain. Retry or select its language.',
          true
        ),
      'UNSUPPORTED_LANGUAGE' => (
          code,
          'This source language is not supported by the on-device translator.',
          false
        ),
      'LANGUAGE_ID_FAILED' => (
          code,
          'Language detection failed on this device. Retry.',
          true
        ),
      'MODEL_UNAVAILABLE' when nativeCode == 101 || nativeCode == 8 => (
          code,
          'The language model needs more free storage. Free space and retry.',
          true
        ),
      'MODEL_UNAVAILABLE' when nativeCode == 7 || nativeCode == 16 => (
          code,
          'The language model could not be accessed on this device. Check device restrictions and retry.',
          true
        ),
      'MODEL_UNAVAILABLE' when nativeCode == 100 || nativeCode == 18 => (
          code,
          'The language model is not compatible with this device.',
          false
        ),
      'MODEL_PENDING' => (
          code,
          'Language model still preparing. Retry later.',
          true
        ),
      'MODEL_UNAVAILABLE' => (
          code,
          'The language model could not download. Check mobile data or Wi-Fi and retry.',
          true
        ),
      'TIMEOUT' when stage == 'downloadingModel' || stage == 'retryingModel' =>
        (
          code,
          'Language model download timed out. Check your connection and retry.',
          true
        ),
      'TIMEOUT' => (code, 'On-device translation timed out. Retry.', true),
      'INFERENCE_FAILED' || 'UNAVAILABLE' => (
          code,
          'The downloaded model could not translate these lyrics. Retry.',
          true
        ),
      'UNCHANGED' when romanizedHindi => (
          code,
          'The Hindi model returned Roman-letter text, not English. Romanized Hindi needs additional transliteration support; native-script Hindi is supported.',
          true
        ),
      'EMPTY' || 'UNCHANGED' => (
          code,
          'No reliable English meaning was produced. Retry or select the source language.',
          true
        ),
      'CANCELLED' => (code, 'Translation was cancelled. Retry.', true),
      _ => ('TRANSLATION_FAILED', 'On-device translation failed. Retry.', true),
    };
    _failure = LyricsMeaningFailure(safeCode, message,
        canRetry: canRetry,
        stage: stage,
        nativeCode: nativeCode,
        sourceLanguage: source);
  }

  void _start(LyricsResult result, bool enabled, {String? sourceLanguage}) {
    _cancelSelfTest();
    final ticket = ++_revision;
    if (_status == LyricsMeaningStatus.loading) _cancel();
    _result = result;
    _enabled = enabled;
    _resetStatus();
    if (!enabled) {
      _cache.clear();
      notifyListeners();
      return;
    }
    if (result.isEmpty || result.verifiedInstrumentalTrack) {
      notifyListeners();
      return;
    }
    if (!supported) {
      _unavailable('UNSUPPORTED_BUILD');
      notifyListeners();
      return;
    }
    final lines = <String>{
      for (final line in result.isSynced
          ? result.syncedLines
              .where((line) => !line.isInstrumentalMarker)
              .map((line) => line.text)
          : result.plainLyrics.split('\n'))
        if (line.trim().isNotEmpty &&
            !LyricLine(timestamp: Duration.zero, text: line)
                .isInstrumentalMarker)
          line.trim()
    }.toList(growable: false);
    if (lines.isEmpty) {
      notifyListeners();
      return;
    }
    if (lines.length > 400 ||
        lines.any((line) => line.length > 512) ||
        lines.fold<int>(0, (count, line) => count + line.length) > 32000) {
      _unavailable('INVALID');
      notifyListeners();
      return;
    }
    // Include exact source text + explicit language selection (if any).
    // Never persist lyrics/translation outside this process.
    final key = '${sourceLanguage ?? 'auto'}\u0000${lines.join('\u0000')}';
    final cached = _cache[key];
    if (cached != null) {
      _meanings = cached;
      _status = LyricsMeaningStatus.ready;
      notifyListeners();
      return;
    }
    _status = LyricsMeaningStatus.loading;
    _stage = 'detecting';
    notifyListeners();
    unawaited(_load(ticket, key, lines, sourceLanguage));
  }

  Future<void> _load(int ticket, String key, List<String> lines,
      String? sourceLanguage) async {
    try {
      final pending = _translate != null
          ? _translate(lines)
          : _translateNative(lines, ticket, sourceLanguage);
      // Model downloads on opted-in cellular can take longer than inference.
      // Keep a bounded timeout and cancel stale inference on track switches.
      final response = await pending.timeout(const Duration(minutes: 5));
      if (ticket != _revision) return;
      _sourceLanguage =
          _safeLanguage(response['sourceLanguage']) ?? _sourceLanguage;
      if (response['status'] == 'alreadyEnglish') {
        _status = LyricsMeaningStatus.alreadyEnglish;
      } else {
        final translated = response['lines'];
        if (response['status'] != 'ok' ||
            translated is! List ||
            translated.length != lines.length ||
            translated.any((line) => line is! String || line.trim().isEmpty)) {
          _unavailable('TRANSLATION_FAILED');
        } else {
          final entries = <String, String>{
            for (int i = 0; i < lines.length; i++)
              if (_englishScript(translated[i] as String) &&
                  !_sameTranslationContent(lines[i], translated[i] as String))
                lines[i]: (translated[i] as String).trim()
          };
          // Unchanged input is not a verified English meaning.
          if (entries.isEmpty) {
            final changedButNotEnglish = List.generate(lines.length, (i) => i).any((i) =>
                !_sameTranslationContent(lines[i], translated[i] as String) &&
                !_englishScript(translated[i] as String));
            _unavailable(changedButNotEnglish ? 'TRANSLATION_FAILED' : 'UNCHANGED',
                romanizedHindi: _sourceLanguage == 'hi' &&
                    lines.any((line) =>
                        RegExp(r'[A-Za-z]').hasMatch(line) &&
                        !RegExp(r'[ऀ-ॿ]').hasMatch(line)));
          } else {
            _meanings = Map.unmodifiable(entries);
            if (_cache.length >= 4) _cache.remove(_cache.keys.first);
            _cache[key] = _meanings;
            _status = LyricsMeaningStatus.ready;
          }
        }
      }
    } on TimeoutException {
      if (ticket != _revision) return;
      _cancel();
      _unavailable('TIMEOUT');
    } on PlatformException catch (error) {
      if (ticket != _revision) return;
      final details = error.details;
      if (details is Map) {
        _stage = _safeStage(details['stage']) ?? _stage;
        _sourceLanguage =
            _safeLanguage(details['sourceLanguage']) ?? _sourceLanguage;
      }
      final native = details is Map ? details['nativeCode'] : null;
      _unavailable(error.code, nativeCode: native is int ? native : null);
    } catch (_) {
      if (ticket != _revision) return;
      _cancel();
      _unavailable('TRANSLATION_FAILED');
    }
    if (ticket == _revision) notifyListeners();
  }

  void invalidateTrack() {
    _cancelSelfTest();
    ++_revision;
    if (_status == LyricsMeaningStatus.loading) _cancel();
    _result = null;
    _backgroundResumeUsed = false;
    _resetStatus();
    // Retain the bounded cache only while the option remains enabled.
    notifyListeners();
  }

  /// A language override is optional, explicit, per-track and non-persistent.
  /// Native code always validates it against its actual supported languages.
  void retry(LyricsResult result, {String? sourceLanguage}) {
    if (!identical(_result, result) ||
        !_enabled ||
        _status == LyricsMeaningStatus.loading) {
      return;
    }
    if (sourceLanguage != null && _safeLanguage(sourceLanguage) == null) return;
    _backgroundResumeUsed = false;
    _start(result, true,
        sourceLanguage: sourceLanguage ??
            (_failure?.code == 'MODEL_PENDING'
                ? _failure?.sourceLanguage
                : null));
  }

  @override
  void dispose() {
    _cancelSelfTest();
    ++_revision;
    if (_status == LyricsMeaningStatus.loading) _cancel();
    if (supported && _translate == null) _channel.setMethodCallHandler(null);
    _cache.clear();
    _meanings = const {};
    super.dispose();
  }
}
