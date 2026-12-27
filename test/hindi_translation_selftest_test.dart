import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_meaning.dart';
import 'package:soulstream/services/lyrics_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.soulstream.app/lyrics_translation');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  // All platform invocations are simulated; real phone ML Kit remains untested.
  test(
      'synthetic explicit self-test routes only fixed native Hindi and captures stage',
      () async {
    final pending = Completer<Map<String, Object?>>();
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      return pending.future;
    });
    final s = LyricsMeaningService(supported: true);
    try {
      expect(calls, isEmpty);
      final test = s.runHindiSelfTest();
      await Future<void>.delayed(Duration.zero);
      expect(calls.single.method, 'translateLines');
      final args = calls.single.arguments as Map;
      expect(args['requestId'], lessThan(0));
      expect(args['sourceLanguage'], isNull);
      expect(args['lines'], ['आज मौसम अच्छा है और मैं घर जा रहा हूँ।']);
      await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec()
              .encodeMethodCall(MethodCall('translationProgress', {
            'requestId': args['requestId'],
            'stage': 'downloadingModel',
            'sourceLanguage': 'hi'
          })),
          (_) {});
      expect(s.selfTestSummary, contains('downloadingModel'));
      expect(s.selfTestSummary, contains('Detected language: hi'));
      pending.complete({
        'status': 'ok',
        'sourceLanguage': 'hi',
        'lines': ['Today the weather is nice and I am going home.']
      });
      await test;
      expect(s.selfTestSummary, contains('Inference returned'));
      expect(s.selfTestSummary, contains('Today the weather is nice'));
      s.clearSelfTest();
      expect(s.selfTestSummary, 'Stage: Not run');
    } finally {
      s.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test('failure only safe code, and active song outranks self-test', () async {
    final calls = <MethodCall>[];
    final jobs = <Completer<Map<String, Object?>>>[];
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      if (call.method != 'translateLines') return Future.value(null);
      final next = Completer<Map<String, Object?>>();
      jobs.add(next);
      return next.future;
    });
    final s = LyricsMeaningService(supported: true);
    const sample = LyricsResult(isSynced: true, syncedLines: [
      LyricLine(timestamp: Duration(seconds: 1), text: 'आज धूप है।'),
    ]);
    try {
      final test = s.runHindiSelfTest();
      await Future<void>.delayed(Duration.zero);
      jobs[0].completeError(PlatformException(
          code: 'MODEL_PENDING',
          message: 'Do not show this',
          details: {
            'stage': 'downloadingModel',
            'sourceLanguage': 'hi',
            'nativeCode': 17
          }));
      await test;
      expect(s.selfTestSummary, contains('downloadingModel — MODEL_PENDING'));
      expect(s.selfTestSummary, contains('ML Kit code: 17'));
      expect(s.selfTestSummary, isNot(contains('Do not show this')));
      final test2 = s.runHindiSelfTest();
      await Future<void>.delayed(Duration.zero);
      s.use(sample, true);
      await Future<void>.delayed(Duration.zero);
      expect(s.selfTestSummary, contains('Cancelled for song translation'));
      expect(s.canRunSelfTest, isFalse);
      jobs[1].complete({
        'status': 'ok',
        'sourceLanguage': 'hi',
        'lines': ['Stale diagnostic']
      });
      await test2;
      expect(s.selfTestSummary, isNot(contains('Stale diagnostic')));
      jobs[2].complete({
        'status': 'ok',
        'sourceLanguage': 'hi',
        'lines': ['It is sunny today.']
      });
      await Future<void>.delayed(Duration.zero);
      expect(s.meaningFor(sample, sample.syncedLines.first.text),
          'It is sunny today.');
      expect(calls.where((c) => c.method == 'cancel'), hasLength(1));
    } finally {
      s.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    }
  });
  test(
      'Romanized and Urdu fixed sample comparison distinguish no-inference and actual output',
      () async {
    final calls = <MethodCall>[];
    final replies = <Map<String, Object?>>[
      {'status': 'alreadyEnglish', 'sourceLanguage': 'en'},
      {
        'status': 'ok',
        'sourceLanguage': 'hi',
        'lines': ['Aaj Mausam Achha Hai Aur Main Ghar Ja Raha Hoon']
      },
      {
        'status': 'ok',
        'sourceLanguage': 'hi',
        'lines': ['Today the weather is nice and I am going home.']
      },
      {
        'status': 'ok',
        'sourceLanguage': 'ur',
        'lines': ['Today the weather is nice and I am going home.']
      },
      {
        'status': 'ok',
        'sourceLanguage': 'hi',
        'lines': ['Incorrect source detection']
      },
    ];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return replies.removeAt(0);
    });
    final s = LyricsMeaningService(supported: true);
    try {
      await s.runRomanizedHindiSelfTest();
      expect(s.selfTestSummary, contains('Sample: Hindi (Romanized)'));
      expect(s.selfTestSummary, contains('Detected language: en'));
      expect(s.selfTestSummary, contains('no inference'));
      expect(s.selfTestSummary, isNot(contains('Inference returned')));
      expect((calls.last.arguments as Map)['lines'],
          ['Aaj mausam achha hai aur main ghar ja raha hoon.']);
      expect((calls.last.arguments as Map)['sourceLanguage'], isNull);
      await s.runRomanizedHindiSelfTest();
      expect(s.selfTestSummary, contains('UNCHANGED'));
      await s.runRomanizedHindiSelfTest();
      expect(
          s.selfTestSummary, contains('Inference returned (review wording)'));
      await s.runUrduSelfTest();
      expect(s.selfTestSummary, contains('Sample: Urdu (native script)'));
      expect(s.selfTestSummary, contains('Detected language: ur'));
      expect(s.selfTestSummary, contains('Inference returned'));
      expect((calls.last.arguments as Map)['lines'],
          ['آج موسم اچھا ہے اور میں گھر جا رہا ہوں۔']);
      expect((calls.last.arguments as Map)['sourceLanguage'], isNull);
      await s.runUrduSelfTest();
      expect(s.selfTestSummary, contains('UNEXPECTED_LANGUAGE'));
      expect(s.selfTestSummary, isNot(contains('Incorrect source detection')));
      s.clearSelfTest();
      expect(s.selfTestSummary, 'Stage: Not run');
    } finally {
      s.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    }
  });
  test(
      'all approved Indian diagnostic samples run one explicit source or auto request only',
      () async {
    final calls = <MethodCall>[];
    final pending = <Completer<Map<String, Object?>>>[];
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      if (call.method != 'translateLines') return Future.value(null);
      final reply = Completer<Map<String, Object?>>();
      pending.add(reply);
      return reply.future;
    });
    final s = LyricsMeaningService(supported: true);
    try {
      expect(
          LyricsDiagnosticSample.values
              .map((sample) => sample.language)
              .toSet(),
          {'hi', 'ta', 'te', 'bn', 'mr', 'gu', 'kn', 'ur'});
      expect(LyricsDiagnosticSample.values.length, 9);
      expect(calls, isEmpty);
      for (final sample in LyricsDiagnosticSample.values) {
        for (final force in [false, true]) {
          final priorCount = calls.length;
          final job = s.runDiagnosticSample(sample, forceSource: force);
          await Future<void>.delayed(Duration.zero);
          // Concurrent taps must not trigger a second model/job.
          await s.runDiagnosticSample(sample, forceSource: !force);
          expect(calls, hasLength(priorCount + 1));
          final args = calls.last.arguments as Map;
          expect(calls.last.method, 'translateLines');
          expect(args['requestId'], lessThan(0));
          expect(args['lines'], [sample.text]);
          expect(args['sourceLanguage'], force ? sample.language : null);
          pending.last.complete({
            'status': 'ok',
            'sourceLanguage': sample.language,
            'lines': ['The weather is nice today. I am going home.']
          });
          await job;
          expect(s.selfTestSummary, contains('Sample: ${sample.label}'));
          expect(
              s.selfTestSummary,
              contains(force
                  ? 'Explicit source (detection bypassed)'
                  : 'Auto-detect'));
          expect(
              s.selfTestSummary,
              contains(force
                  ? 'Source model: ${sample.language}'
                  : 'Detected language: ${sample.language}'));
          expect(s.selfTestSummary, contains('Inference returned'));
        }
      }
      expect(calls.length, 18);
    } finally {
      s.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test(
      'incorrect English and failed output permit explicit track-scoped correction without automatic fallback',
      () async {
    final calls = <MethodCall>[];
    final jobs = <Completer<Map<String, Object?>>>[];
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      if (call.method != 'translateLines') return Future.value(null);
      final reply = Completer<Map<String, Object?>>();
      jobs.add(reply);
      return reply.future;
    });
    final s = LyricsMeaningService(supported: true);
    const sample = LyricsResult(isSynced: true, syncedLines: [
      LyricLine(timestamp: Duration(seconds: 1), text: 'आज मौसम अच्छा है।'),
    ]);
    const next = LyricsResult(isSynced: true, syncedLines: [
      LyricLine(timestamp: Duration(seconds: 2), text: 'আজ আবহাওয়া ভালো।'),
    ]);
    try {
      expect(lyricsSourceLanguageChoices.keys.toSet(),
          {'hi', 'ta', 'te', 'bn', 'mr', 'gu', 'kn', 'ur', 'ru', 'en'});
      expect(s.canChooseSourceLanguage(sample), isFalse);
      s.use(sample, true);
      await Future<void>.delayed(Duration.zero);
      expect(s.canChooseSourceLanguage(sample), isFalse);
      jobs[0].complete({'status': 'alreadyEnglish', 'sourceLanguage': 'en'});
      await Future<void>.delayed(Duration.zero);
      expect(s.statusFor(sample), LyricsMeaningStatus.alreadyEnglish);
      expect(s.canChooseSourceLanguage(sample), isTrue);
      expect(jobs, hasLength(1));
      s.retry(sample, sourceLanguage: 'hi');
      await Future<void>.delayed(Duration.zero);
      expect((calls.last.arguments as Map)['sourceLanguage'], 'hi');
      jobs[1].complete({
        'status': 'ok',
        'sourceLanguage': 'hi',
        'lines': [sample.syncedLines.first.text]
      });
      await Future<void>.delayed(Duration.zero);
      expect(s.failureFor(sample)?.code, 'UNCHANGED');
      expect(s.canChooseSourceLanguage(sample), isTrue);
      s.retry(sample, sourceLanguage: 'hi');
      await Future<void>.delayed(Duration.zero);
      jobs[2].completeError(PlatformException(
          code: 'INFERENCE_FAILED',
          details: {'stage': 'translating', 'sourceLanguage': 'hi'}));
      await Future<void>.delayed(Duration.zero);
      expect(s.canChooseSourceLanguage(sample), isTrue);
      s.retry(sample, sourceLanguage: 'hi');
      await Future<void>.delayed(Duration.zero);
      jobs[3].complete({
        'status': 'ok',
        'sourceLanguage': 'hi',
        'lines': ['The weather is nice today.']
      });
      await Future<void>.delayed(Duration.zero);
      expect(s.statusFor(sample), LyricsMeaningStatus.ready);
      expect(s.canChooseSourceLanguage(sample), isFalse);
      s.use(next, true);
      await Future<void>.delayed(Duration.zero);
      expect((calls.last.arguments as Map)['sourceLanguage'], isNull);
      expect(s.canChooseSourceLanguage(sample), isFalse);
      s.retry(sample, sourceLanguage: 'hi');
      expect(jobs, hasLength(5));
      jobs[4].completeError(PlatformException(code: 'UNSUPPORTED_LANGUAGE'));
      await Future<void>.delayed(Duration.zero);
      expect(s.canChooseSourceLanguage(next), isTrue);
      s.use(next, false);
      expect(s.canChooseSourceLanguage(next), isFalse);
    } finally {
      s.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    }
  });
}
