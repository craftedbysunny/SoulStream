import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/models/song.dart';
import '../lib/services/original_automix.dart';
import '../lib/services/playback_engine_config.dart';

Song _song(String id) => Song(id: id, title: id, artist: 'Synthetic test',
  album: '', imageUrl: '', audioUrl: '/authorized-fixture/$id.wav',
  duration: const Duration(seconds: 80));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.soulstream.app/original_automix');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  final outgoing = _song('a'), incoming = _song('b');
  final raw = <String, dynamic>{
    'accepted': true, 'token': '123456789012345678901234567890ab',
    'path': '/private-cache/original-transition.wav',
    'transitionStartFrame': 44 * 44100, 'transitionFrames': 16 * 44100,
    'incomingWarpStart': 8.0, 'incomingWarpEnd': 24.0, 'releaseTargetEnd': 30.48,
    'sourceMap': [0.0, 10.0, 30.0, 80.0],
    'targetMap': [0.0, 8.0, 24.0, 74.0],
  };
  test('optional model status never downloads; explicit actions only', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'status') {
        return {'supported': true, 'present': false, 'downloading': false,
          'downloadedBytes': 0, 'totalBytes': 342364305};
      }
      return null;
    });
    const models = OriginalAutoMixModelControl();
    final status = await models.status();
    expect(status.supported, isTrue);
    expect(status.present, isFalse);
    expect(status.progress, 0.0);
    expect(calls, ['status']);
    await models.download();
    await models.cancelDownload();
    await models.remove();
    expect(calls, ['status', 'downloadModels', 'cancelDownload', 'removeModels']);
  });
  test('optional status clamps progress and marks installed separately', () {
    final status = OriginalAutoMixModelStatus.fromMap({
      'supported': true, 'present': false, 'downloading': true,
      'downloadedBytes': 50, 'totalBytes': 100,
    });
    expect(status.progress, .5);
    expect(status.present, isFalse);
    expect(OriginalAutoMixModelStatus.fromMap({'downloadedBytes': 200, 'totalBytes': 100}).progress, 1);
  });

  test('original source map preserved at transition and native-speed suffix', () {
    final plan = OriginalAutoMixPlan.parse(raw, outgoing, incoming)!;
    expect(plan.start, const Duration(seconds: 44));
    expect(plan.sourcePosition(const Duration(seconds: 44)), const Duration(seconds: 10));
    expect(plan.sourcePosition(const Duration(seconds: 60)), const Duration(seconds: 30));
    expect(plan.renderedPosition(const Duration(seconds: 30)), const Duration(seconds: 60));
    expect(plan.sourcePosition(const Duration(seconds: 110)), const Duration(seconds: 80));
  });
  test('rejects failing original QA, nonmonotonic map, invalid token', () {
    expect(OriginalAutoMixPlan.parse({...raw, 'accepted': false}, outgoing, incoming), isNull);
    expect(OriginalAutoMixPlan.parse({...raw, 'sourceMap': [0.0, 30.0, 10.0, 80.0]}, outgoing, incoming), isNull);
    expect(OriginalAutoMixPlan.parse({...raw, 'token': '../wrong'}, outgoing, incoming), isNull);
    expect(OriginalAutoMixPlan.parse({...raw, 'sourceMap': 'bad'}, outgoing, incoming), isNull);
  });
  test('ordinary builds never enable unvalidated original playback route', () {
    if (!originalAutoMixDeviceTest) {
      expect(OriginalAutoMixCoordinator().eligible(outgoing, incoming), isFalse);
    }
  });
  test('original QA gate honors manual crossfade fallback', () {
    final fallback = PlaybackConflictResolver.resolve(
      route: const AudioRouteSnapshot.unknown(), automixEnabled: true,
      automixModelInstalled: true, manualCrossfadeSeconds: 5,
    );
    expect(fallback.automixActive, isFalse);
    expect(fallback.crossfadeActive, isTrue);
    final prepared = PlaybackConflictResolver.resolve(
      route: const AudioRouteSnapshot.unknown(), automixEnabled: true,
      automixModelInstalled: true, originalAutomixQaAccepted: true,
      manualCrossfadeSeconds: 5,
    );
    expect(prepared.automixActive, isTrue);
    expect(prepared.crossfadeActive, isFalse);
  });
  test('runtime unavailable: no preparation or model installed claim', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'status') return {'present': false};
      return null;
    });
    final coordinator = OriginalAutoMixCoordinator(deviceTestEnabled: true);
    await coordinator.prepare(outgoing, incoming, 'balanced');
    expect(calls, ['status']);
    expect(coordinator.modelVerified, isFalse);
    expect(coordinator.ready, isNull);
  });
  test('failed original renderer QA does not activate transition', () async {
    messenger.setMockMethodCallHandler(channel, (call) async =>
        call.method == 'status' ? {'present': true} : {'accepted': false});
    final coordinator = OriginalAutoMixCoordinator(deviceTestEnabled: true);
    await coordinator.prepare(outgoing, incoming, 'balanced');
    expect(coordinator.ready, isNull);
    expect(coordinator.takeIfReady(outgoing, incoming, const Duration(seconds: 44)), isNull);
  });
  test('late completion after cancellation discards private lease', () async {
    final result = Completer<Map<String, dynamic>>();
    final started = Completer<void>();
    final discarded = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'status') return {'present': true};
      if (call.method == 'prepare') {
        started.complete();
        return result.future;
      }
      if (call.method == 'discard') discarded.add(call.arguments['token'] as String);
      return null;
    });
    final coordinator = OriginalAutoMixCoordinator(deviceTestEnabled: true);
    final pending = coordinator.prepare(outgoing, incoming, 'balanced');
    await started.future;
    coordinator.cancel();
    result.complete(raw);
    await pending;
    expect(coordinator.ready, isNull);
    expect(discarded, [raw['token']]);
  });

}
