import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/services/lyrics_meaning.dart';
import '../lib/services/lyrics_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const sample = LyricsResult(
    isSynced: true,
    syncedLines: [
      LyricLine(timestamp: Duration(seconds: 1), text: 'नमस्ते, आज धूप है।'),
    ],
  );

  test('model failures are actionable and never expose native text', () async {
    final service = LyricsMeaningService(
      supported: true,
      cancel: () {},
      translate: (_) async => throw PlatformException(
        code: 'MODEL_UNAVAILABLE',
        message: 'Private native data must never appear',
        details: {
          'stage': 'downloadingModel',
          'nativeCode': 17,
          'sourceLanguage': 'hi'
        },
      ),
    );
    service.use(sample, true);
    await Future<void>.delayed(Duration.zero);
    final failure = service.failureFor(sample)!;
    expect(failure.code, 'MODEL_UNAVAILABLE');
    expect(failure.nativeCode, 17);
    expect(failure.sourceLanguage, 'hi');
    expect(failure.message, contains('mobile data or Wi-Fi'));
    expect(failure.message, isNot(contains('Private native data')));
    expect(failure.canRetry, isTrue);
    service.dispose();
  });

  test('storage, incompatible model, and language errors are distinct',
      () async {
    final codes = [
      PlatformException(
          code: 'MODEL_UNAVAILABLE', details: {'nativeCode': 101}),
      PlatformException(
          code: 'MODEL_UNAVAILABLE', details: {'nativeCode': 100}),
      PlatformException(code: 'AMBIGUOUS_LANGUAGE'),
      PlatformException(code: 'UNSUPPORTED_LANGUAGE'),
    ];
    final service = LyricsMeaningService(
      supported: true,
      cancel: () {},
      translate: (_) async => throw codes.removeAt(0),
    );
    service.use(sample, true);
    await Future<void>.delayed(Duration.zero);
    expect(service.failureFor(sample)!.message, contains('free storage'));
    service.retry(sample);
    await Future<void>.delayed(Duration.zero);
    expect(service.failureFor(sample)!.canRetry, isFalse);
    expect(service.failureFor(sample)!.message, contains('not compatible'));
    service.retry(sample);
    await Future<void>.delayed(Duration.zero);
    expect(
        service.failureFor(sample)!.message, contains('select its language'));
    service.retry(sample);
    await Future<void>.delayed(Duration.zero);
    expect(service.failureFor(sample)!.code, 'UNSUPPORTED_LANGUAGE');
    expect(service.failureFor(sample)!.canRetry, isFalse);
    service.dispose();
  });

  test('synthetic translations display only for their own source lines',
      () async {
    const originals = {
      'hi': 'नमस्ते, आज धूप है।',
      'hi-Latn': 'Aaj dhoop hai, dost.',
      'ru': 'Сегодня светит солнце.',
      'ta': 'இன்று சூரியன் ஒளிர்கிறது.',
      'te': 'ఈ రోజు సూర్యుడు ప్రకాశిస్తున్నాడు.',
    };
    final service = LyricsMeaningService(
      supported: true,
      cancel: () {},
      translate: (lines) async {
        expect(originals.values, contains(lines.single));
        return {
          'status': 'ok',
          'lines': ['The sun is shining today.']
        };
      },
    );
    LyricsResult? previous;
    for (final original in originals.values) {
      final result = LyricsResult(isSynced: true, syncedLines: [
        LyricLine(timestamp: const Duration(seconds: 2), text: original)
      ]);
      service.use(result, true);
      await Future<void>.delayed(Duration.zero);
      expect(service.statusFor(result), LyricsMeaningStatus.ready);
      expect(service.meaningFor(result, original), 'The sun is shining today.');
      if (previous != null)
        expect(service.statusFor(previous), LyricsMeaningStatus.idle);
      expect(result.syncedLines.single.text, original);
      previous = result;
    }
    service.dispose();
  });

  test(
      'case-only and punctuation-only output from Roman Hindi is not a translation',
      () async {
    const original = 'Aaj mausam achha hai aur main ghar ja raha hoon.';
    const native = 'आज मौसम अच्छा है और मैं घर जा रहा हूँ।';
    const translated = "Today the weather is good and I'm going home.";
    const roman = LyricsResult(isSynced: true, syncedLines: [
      LyricLine(timestamp: Duration(seconds: 1), text: original),
    ]);
    const mixed = LyricsResult(isSynced: true, syncedLines: [
      LyricLine(timestamp: Duration(seconds: 1), text: original),
      LyricLine(timestamp: Duration(seconds: 2), text: native),
    ]);
    final responses = <List<String>>[
      ['Aaj Mausam Achha Hai Aur Main Ghar Ja Raha Hoon'],
      ['AAJ MAUSAM, ACHHA HAI AUR MAIN GHAR JA RAHA HOON!'],
      ['Aaj Mausam Achha Hai Aur Main Ghar Ja Raha Hoon', translated],
      [translated],
    ];
    final service = LyricsMeaningService(
        supported: true,
        cancel: () {},
        translate: (_) async => {
              'status': 'ok',
              'sourceLanguage': 'hi',
              'lines': responses.removeAt(0),
            });
    service.use(roman, true);
    await Future<void>.delayed(Duration.zero);
    expect(service.failureFor(roman)?.code, 'UNCHANGED');
    expect(service.failureFor(roman)?.message,
        contains('Romanized Hindi needs additional transliteration support'));
    expect(service.meaningFor(roman, original), isNull);
    service.retry(roman);
    await Future<void>.delayed(Duration.zero);
    expect(service.failureFor(roman)?.code, 'UNCHANGED');
    expect(service.meaningFor(roman, original), isNull);
    service.use(mixed, true);
    await Future<void>.delayed(Duration.zero);
    expect(service.statusFor(mixed), LyricsMeaningStatus.ready);
    expect(service.meaningFor(mixed, original), isNull);
    expect(service.meaningFor(mixed, native), translated);
    service.use(roman, true);
    await Future<void>.delayed(Duration.zero);
    expect(service.statusFor(roman), LyricsMeaningStatus.ready);
    expect(service.meaningFor(roman, original), translated);
    service.dispose();
  });

  test('non-English script cannot be displayed as English meaning', () async {
    const source = 'आज मौसम अच्छा है।';
    const lyrics = LyricsResult(isSynced: true, syncedLines: [
      LyricLine(timestamp: Duration(seconds: 1), text: source),
    ]);
    final service = LyricsMeaningService(
        supported: true,
        cancel: () {},
        translate: (_) async => {
              'status': 'ok',
              'sourceLanguage': 'hi',
              'lines': ['आज मौसम अच्छा नहीं है।'],
            });
    service.use(lyrics, true);
    await Future<void>.delayed(Duration.zero);
    expect(service.meaningFor(lyrics, source), isNull);
    expect(service.failureFor(lyrics)?.code, 'TRANSLATION_FAILED');
    service.dispose();
  });

  test(
      'native progress is ticket guarded; explicit override does not reuse Auto cache',
      () async {
    const channel = MethodChannel('com.soulstream.app/lyrics_translation');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final native = <MethodCall>[];
    final pending = <Completer<Map<String, Object?>>>[];
    messenger.setMockMethodCallHandler(channel, (call) {
      native.add(call);
      if (call.method == 'translateLines') {
        final next = Completer<Map<String, Object?>>();
        pending.add(next);
        return next.future;
      }
      return Future.value(null);
    });
    final service = LyricsMeaningService(supported: true);
    try {
      service.use(sample, true);
      await Future<void>.delayed(Duration.zero);
      final args = native.last.arguments as Map;
      final id = args['requestId'] as int;
      Future<void> event(int ticket, String stage) async {
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall(
              'translationProgress', {'requestId': ticket, 'stage': stage})),
          (_) {},
        );
      }

      await event(id, 'downloadingModel');
      expect(service.statusMessageFor(sample), contains('language model'));
      await event(id + 5, 'retryingModel');
      expect(service.statusMessageFor(sample), isNot(contains('Retrying')));
      pending.first
          .complete({'status': 'alreadyEnglish', 'sourceLanguage': 'en'});
      await Future<void>.delayed(Duration.zero);
      expect(service.statusFor(sample), LyricsMeaningStatus.alreadyEnglish);
      service.retry(sample, sourceLanguage: 'hi');
      await Future<void>.delayed(Duration.zero);
      expect((native.last.arguments as Map)['sourceLanguage'], 'hi');
      final second = (native.last.arguments as Map)['requestId'] as int;
      await event(id, 'retryingModel');
      expect(service.statusMessageFor(sample), contains('Detecting'));
      await event(second, 'translating');
      expect(service.statusMessageFor(sample), contains('Translating'));
      pending.last.complete({
        'status': 'ok',
        'sourceLanguage': 'hi',
        'lines': ['Hello, it is sunny today.']
      });
      await Future<void>.delayed(Duration.zero);
      expect(service.meaningFor(sample, sample.syncedLines.first.text),
          'Hello, it is sunny today.');
    } finally {
      service.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test(
      'background model ready resumes only the current matching opted-in lyrics once',
      () async {
    const channel = MethodChannel('com.soulstream.app/lyrics_translation');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final native = <MethodCall>[];
    var requests = 0;
    final pending = <Completer<Map<String, Object?>>>[];
    messenger.setMockMethodCallHandler(channel, (call) {
      native.add(call);
      if (call.method != 'translateLines') return Future.value(null);
      requests++;
      final next = Completer<Map<String, Object?>>();
      pending.add(next);
      return next.future;
    });
    final service = LyricsMeaningService(supported: true);
    const other = LyricsResult(isSynced: true, syncedLines: [
      LyricLine(timestamp: Duration(seconds: 7), text: 'आज मौसम अच्छा है।')
    ]);
    Future<void> ready(String source) async {
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
            MethodCall('translationModelReady', {'sourceLanguage': source})),
        (_) {},
      );
      await Future<void>.delayed(Duration.zero);
    }

    void pendingError(int index) => pending[index].completeError(
          PlatformException(
            code: 'MODEL_PENDING',
            details: {'stage': 'downloadingModel', 'sourceLanguage': 'hi'},
          ),
        );

    try {
      service.use(sample, true);
      await Future<void>.delayed(Duration.zero);
      pendingError(0);
      await Future<void>.delayed(Duration.zero);
      expect(service.failureFor(sample)?.code, 'MODEL_PENDING');
      expect(service.statusMessageFor(sample), contains('Retry later'));
      await ready('ru');
      expect(requests, 1);
      await ready('hi');
      expect(requests, 2);
      expect((native.last.arguments as Map)['sourceLanguage'], 'hi');
      await ready('hi'); // Duplicate ready while already loading.
      expect(requests, 2);
      pending[1].complete({
        'status': 'ok',
        'sourceLanguage': 'hi',
        'lines': ['Hello, it is sunny today.']
      });
      await Future<void>.delayed(Duration.zero);
      expect(service.statusFor(sample), LyricsMeaningStatus.ready);
      await ready('hi');
      expect(requests, 2);

      service.use(other, true);
      await Future<void>.delayed(Duration.zero);
      pendingError(2);
      await Future<void>.delayed(Duration.zero);
      service.use(other, false);
      await ready('hi');
      expect(requests, 3, reason: 'opt-out cannot resurrect translation');
      expect(service.statusFor(other), LyricsMeaningStatus.idle);
      expect(service.meaningFor(sample, sample.syncedLines.first.text), isNull);
    } finally {
      service.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    }
  });
}
