import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/analytics_consent.dart';
import 'package:soulstream/services/analytics_events.dart';
import 'package:soulstream/services/analytics_runtime.dart';
import 'package:soulstream/services/diagnostics.dart';

class _RecordingSink implements AnalyticsEventSink {
  final events = <AnalyticsEvent>[];
  @override
  Future<void> emit(AnalyticsEvent event) async => events.add(event);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('actual local Diagnostics.record emits only consented coarse failures',
      () async {
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('com.soulstream.app/local_audio');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);

    final previousFlutterHandler = FlutterError.onError;
    final previousPlatformHandler = PlatformDispatcher.instance.onError;
    final runtime = AnalyticsRuntime.instance;
    final consent = AnalyticsConsent.instance;
    final sink = _RecordingSink();
    addTearDown(() async {
      runtime.installSink(const NoopAnalyticsEventSink());
      await consent.setDecision(false);
      binding.removeObserver(runtime);
      FlutterError.onError = previousFlutterHandler;
      PlatformDispatcher.instance.onError = previousPlatformHandler;
      messenger.setMockMethodCallHandler(channel, null);
    });

    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    runtime.initialize();
    runtime.installSink(sink);
    await consent.ready;

    final previous = Diagnostics.counts['playback'] ?? 0;
    Diagnostics.record(DiagnosticEvent.playback);
    await Future<void>.delayed(Duration.zero);
    expect(Diagnostics.counts['playback'], previous + 1);
    expect(sink.events, isEmpty);

    await consent.setDecision(true);
    // Session setup awaits local preferences; never wait on Firebase.
    for (var i = 0; i < 20 && !runtime.active; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(runtime.active, isTrue);
    for (var i = 0; i < 10; i++) {
      Diagnostics.record(DiagnosticEvent.playback);
      Diagnostics.record(DiagnosticEvent.download);
    }
    await Future<void>.delayed(Duration.zero);
    final failures =
        sink.events.where((event) => event.name == 'diagnostic_failure');
    expect(failures.map((event) => event.fields).toList(), [
      {'area': 'playback'}, {'area': 'download'},
    ]);

    await consent.setDecision(false);
    Diagnostics.record(DiagnosticEvent.recommendations);
    await Future<void>.delayed(Duration.zero);
    expect(failures.length, 2);
    expect(Diagnostics.counts['playback'], previous + 11);
  });
}
