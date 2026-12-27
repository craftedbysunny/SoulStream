import 'package:flutter/foundation.dart';

enum StartupSource { local, cache, catalog, direct }

/// Local diagnostic landmarks only; these do not affect scheduling.
enum StartupMilestone {
  outgoingPaused,
  selectionCheckpoint,
  downloadsReady,
  audioSettingsReady,
  cacheLookupBegins,
  cacheLookupEnds,
  catalogCandidateWaitBegins,
  catalogFirstCandidateReady,
  catalogCandidatesFinished,
}

/// In-memory, explicitly armed, one-request probe. No track identifiers,
/// playback URLs, absolute timestamps, or upload/report integration.
class PlaybackStartDiagnostics extends ChangeNotifier {
  PlaybackStartDiagnostics({Duration Function()? now})
      : _now = now ?? _monotonicNow();

  static final instance = PlaybackStartDiagnostics();

  static Duration Function() _monotonicNow() {
    final clock = Stopwatch()..start();
    return () => clock.elapsed;
  }

  final Duration Function() _now;
  bool armed = false;
  int? _request;
  Duration? _start, _resolveStart, _resolveEnd, _prepareStart, _prepareEnd;
  Duration? _ready, _play, _advanced, _lastPosition;
  Duration _prepareTotal = Duration.zero;
  int _attempts = 0;
  StartupSource? _source, _attemptedSource;
  final _milestones = <StartupMilestone, Duration>{};
  String _state = 'Off';

  bool measuring(int request) => _request == request && _state == 'Measuring';

  void arm() {
    clear();
    armed = true;
    _state = 'Waiting for next song selection';
    notifyListeners();
  }

  void clear() {
    armed = false;
    _request = null;
    _start = _resolveStart = _resolveEnd = _prepareStart = _prepareEnd = null;
    _ready = _play = _advanced = _lastPosition = null;
    _prepareTotal = Duration.zero;
    _attempts = 0;
    _source = _attemptedSource = null;
    _milestones.clear();
    _state = 'Off';
    notifyListeners();
  }

  /// Called at public selection entry, before selection setup awaits anything.
  /// New nonselection requests cancel unfinished captures; completed results
  /// remain available for inspection until the next explicit selection or clear.
  void begin(int request, {required bool explicitSelection}) {
    if (!armed || !explicitSelection) {
      if (_state == 'Measuring') cancel();
      return;
    }
    armed = false;
    _request = request;
    _start = _now();
    _state = 'Measuring';
    notifyListeners();
  }

  /// An explicitly armed selection that cannot enter the local player still
  /// produces a clear reason. Never record a song or a remote session ID.
  void unavailableSelection(String reason) {
    if (!armed) return;
    armed = false;
    _state = reason;
    notifyListeners();
  }

  void landmark(int request, StartupMilestone milestone) {
    if (measuring(request)) _milestones.putIfAbsent(milestone, _now);
  }

  void attemptingSource(int request, StartupSource source) {
    if (measuring(request)) _attemptedSource = source;
  }

  void resolverStart(int request) {
    if (measuring(request)) _resolveStart ??= _now();
  }

  void resolverEnd(int request, StartupSource source) {
    if (measuring(request)) {
      _resolveEnd = _now();
      _source = source;
    }
  }

  Future<T> prepare<T>(
    int request,
    Future<T> Function() operation,
  ) {
    if (!measuring(request)) return operation();
    return _prepare(request, operation);
  }

  Future<T> _prepare<T>(
    int request,
    Future<T> Function() operation,
  ) async {
    final start = _now();
    _prepareStart ??= start;
    _attempts++;
    try {
      final value = await operation();
      return value;
    } finally {
      if (measuring(request)) {
        _prepareEnd = _now();
        _prepareTotal += _prepareEnd! - start;
      }
    }
  }

  void ready(int request) {
    if (measuring(request)) _ready ??= _now();
  }

  void playRequested(int request) {
    if (measuring(request)) _play ??= _now();
  }

  void position(int request, Duration position, {required bool playingReady}) {
    if (!measuring(request) || _play == null) return;
    if (!playingReady) {
      _lastPosition = null;
      return;
    }
    final prior = _lastPosition;
    _lastPosition = position;
    // Two observed samples avoid accepting a seek/initial-position emission
    // as audio onset. This is a player-position proxy, not audible output.
    if (prior != null && position > prior) {
      _advanced = _now();
      _lastPosition = null;
      _state = 'Complete';
      notifyListeners();
    }
  }

  void cancel([String reason = 'Cancelled']) {
    if (_state != 'Measuring') return;
    _lastPosition = null;
    _state = reason;
    notifyListeners();
  }

  String get summary {
    String at(Duration? mark) => mark == null || _start == null
        ? '—'
        : '${(mark - _start!).inMilliseconds} ms';
    final resolverElapsed = _resolveStart == null || _resolveEnd == null
        ? null
        : _resolveEnd! - _resolveStart! - _prepareTotal;
    String landmarkAt(StartupMilestone milestone) => at(_milestones[milestone]);
    final candidateWait =
        _milestones[StartupMilestone.catalogCandidateWaitBegins];
    final firstCandidate =
        _milestones[StartupMilestone.catalogFirstCandidateReady];
    return [
      _state,
      if (_request != null) ...[
        'Source selection route: ${_source == StartupSource.catalog ? 'catalog (includes fallback)' : (_source?.name ?? 'unknown')}',
        if (_source == null && _attemptedSource != null)
          'Attempted source route: ${_attemptedSource!.name}',
        'Outgoing pause ready: ${landmarkAt(StartupMilestone.outgoingPaused)}',
        'Selection checkpoint wait finished (write may continue): ${landmarkAt(StartupMilestone.selectionCheckpoint)}',
        'Source selection begins: ${at(_resolveStart)}',
        'Download index ready: ${landmarkAt(StartupMilestone.downloadsReady)}',
        'Audio source settings ready: ${landmarkAt(StartupMilestone.audioSettingsReady)}',
        if (_milestones.containsKey(StartupMilestone.cacheLookupBegins)) ...[
          'Cache lookup begins: ${landmarkAt(StartupMilestone.cacheLookupBegins)}',
          'Cache lookup ends (includes cache prepare if hit): ${landmarkAt(StartupMilestone.cacheLookupEnds)}',
        ],
        if (candidateWait != null) ...[
          'No local-file cache: catalog candidate wait begins: ${at(candidateWait)}',
          'First candidate ready: ${at(firstCandidate)}',
          if (firstCandidate != null)
            'First-candidate wait (may reuse resolver cache): ${(firstCandidate - candidateWait).inMilliseconds} ms',
          'Catalog/fallback selection returned or exhausted: ${landmarkAt(StartupMilestone.catalogCandidatesFinished)}',
        ],
        'Source selection ends: ${at(_resolveEnd)}',
        if (resolverElapsed != null)
          'Resolver / selection excluding prepare: ${resolverElapsed.isNegative ? 0 : resolverElapsed.inMilliseconds} ms',
        'Native prepare begins: ${at(_prepareStart)}',
        'Native prepare ends: ${at(_prepareEnd)}',
        'Native prepare total: ${_prepareTotal.inMilliseconds} ms ($_attempts attempts)',
        'Player ready: ${at(_ready)}',
        'Play requested: ${at(_play)}',
        'First advancing position proxy: ${at(_advanced)}',
        'Elapsed from selection request; not a measurement of audible onset.',
      ],
    ].join('\n');
  }
}
