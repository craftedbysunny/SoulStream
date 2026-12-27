import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import '../lib/services/playback_start_diagnostics.dart';

void main() {
  test('opt-in only; phase durations exclude prepare and reveal no identity',
      () async {
    var time = 0;
    final p = PlaybackStartDiagnostics(now: () => Duration(milliseconds: time));
    p.begin(1, explicitSelection: true);
    p.resolverStart(1);
    await p.prepare(1, () async => 3);
    expect(p.summary, 'Off');
    p.arm();
    p.begin(2, explicitSelection: true);
    time = 100;
    p.resolverStart(2);
    time = 400;
    await p.prepare(2, () async {
      time = 700;
      return 3;
    });
    time = 800;
    await p.prepare(2, () async {
      time = 1500;
      return 4;
    });
    time = 1600;
    p.resolverEnd(2, StartupSource.catalog);
    time = 1660;
    p.ready(2);
    time = 1700;
    p.playRequested(2);
    p.position(1, Duration(milliseconds: 100), playingReady: true);
    p.position(2, Duration.zero, playingReady: true);
    time = 1900;
    p.position(2, Duration(milliseconds: 200), playingReady: true);
    expect(p.summary, contains('Complete'));
    expect(p.summary,
        contains('Source selection route: catalog (includes fallback)'));
    expect(
        p.summary, contains('Resolver / selection excluding prepare: 500 ms'));
    expect(p.summary, contains('Native prepare total: 1000 ms (2 attempts)'));
    expect(p.summary, contains('First advancing position proxy: 1900 ms'));
    expect(p.summary, contains('not a measurement of audible onset'));
  });

  test('cancel and rearm reject stale preparing results and position samples',
      () async {
    var time = 0;
    final p = PlaybackStartDiagnostics(now: () => Duration(milliseconds: time));
    p.arm();
    p.begin(1, explicitSelection: true);
    p.resolverStart(1);
    final pending = Completer<int>();
    final old = p.prepare(1, () => pending.future);
    p.cancel();
    p.arm();
    p.begin(2, explicitSelection: true);
    pending.complete(3);
    await old;
    p.resolverEnd(1, StartupSource.direct);
    p.ready(1);
    p.playRequested(1);
    p.position(1, Duration(milliseconds: 200), playingReady: true);
    expect(p.summary, contains('Source selection route: unknown'));
    expect(p.summary, contains('Native prepare total: 0 ms (0 attempts)'));
    p.playRequested(2);
    p.position(2, Duration.zero, playingReady: true);
    time = 90;
    p.position(2, Duration(milliseconds: 90), playingReady: false);
    time = 150;
    p.position(2, Duration(milliseconds: 150), playingReady: true);
    expect(p.summary, contains('Measuring'));
    p.begin(3, explicitSelection: false);
    expect(p.summary, contains('Cancelled'));
    p.clear();
    expect(p.summary, 'Off');
  });

  test(
      'missed cache and catalog candidate timing are separate from native prepare',
      () async {
    var ms = 0;
    final p = PlaybackStartDiagnostics(now: () => Duration(milliseconds: ms));
    p.arm();
    p.begin(12, explicitSelection: true);
    ms = 15;
    p.landmark(12, StartupMilestone.outgoingPaused);
    ms = 80;
    p.landmark(12, StartupMilestone.selectionCheckpoint);
    p.resolverStart(12);
    ms = 100;
    p.landmark(12, StartupMilestone.downloadsReady);
    ms = 110;
    p.landmark(12, StartupMilestone.audioSettingsReady);
    p.attemptingSource(12, StartupSource.cache);
    p.landmark(12, StartupMilestone.cacheLookupBegins);
    ms = 160;
    p.landmark(12, StartupMilestone.cacheLookupEnds);
    p.attemptingSource(12, StartupSource.catalog);
    p.landmark(12, StartupMilestone.catalogCandidateWaitBegins);
    ms = 1160;
    p.landmark(12, StartupMilestone.catalogFirstCandidateReady);
    await p.prepare(12, () async {
      ms = 1460;
    });
    p.landmark(12, StartupMilestone.catalogCandidatesFinished);
    p.resolverEnd(12, StartupSource.catalog);
    p.ready(12);
    p.playRequested(12);
    p.position(12, Duration.zero, playingReady: true);
    ms = 1600;
    p.position(12, const Duration(milliseconds: 120), playingReady: true);
    expect(p.summary, contains('Complete'));
    expect(
        p.summary,
        contains(
            'Selection checkpoint wait finished (write may continue): 80 ms'));
    expect(p.summary, contains('Cache lookup begins: 110 ms'));
    expect(p.summary,
        contains('Cache lookup ends (includes cache prepare if hit): 160 ms'));
    expect(p.summary,
        contains('First-candidate wait (may reuse resolver cache): 1000 ms'));
    expect(p.summary, contains('Native prepare total: 300 ms (1 attempts)'));
    expect(p.summary, contains('First advancing position proxy: 1600 ms'));
  });

  test(
      'cache fast path emits no catalog timing; failure and rejection remain inspectable',
      () async {
    var ms = 0;
    final p = PlaybackStartDiagnostics(now: () => Duration(milliseconds: ms));
    p.arm();
    p.begin(1, explicitSelection: true);
    p.resolverStart(1);
    p.attemptingSource(1, StartupSource.cache);
    p.landmark(1, StartupMilestone.cacheLookupBegins);
    await p.prepare(1, () async {
      ms = 40;
    });
    p.landmark(1, StartupMilestone.cacheLookupEnds);
    p.resolverEnd(1, StartupSource.cache);
    p.ready(1);
    p.playRequested(1);
    p.position(1, Duration.zero, playingReady: true);
    ms = 120;
    p.position(1, const Duration(milliseconds: 100), playingReady: true);
    expect(p.summary, contains('Source selection route: cache'));
    expect(p.summary, isNot(contains('catalog candidate wait')));
    p.arm();
    p.begin(2, explicitSelection: true);
    p.attemptingSource(2, StartupSource.catalog);
    p.landmark(2, StartupMilestone.catalogCandidateWaitBegins);
    p.cancel('Playback failed or retrying');
    expect(p.summary, contains('Attempted source route: catalog'));
    expect(p.summary, contains('Playback failed or retrying'));
    p.landmark(2, StartupMilestone.catalogFirstCandidateReady);
    expect(p.summary, contains('First candidate ready: —'));
    p.arm();
    p.unavailableSelection('Selection rejected by existing playback policy');
    expect(p.summary, 'Selection rejected by existing playback policy');
    expect(p.armed, isFalse);
    p.arm();
    p.unavailableSelection(
        'Remote guest selection; local timing not available');
    expect(p.summary, 'Remote guest selection; local timing not available');
  });
}
