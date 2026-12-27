import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';
import 'listening_insights.dart';
import 'youtube_music_auth.dart';
import 'spotify_oauth.dart';

/// Tracks daily in-app and active playback time, persisted per calendar day.
class UsageTracker extends ChangeNotifier {
  static final UsageTracker _instance = UsageTracker._internal();
  factory UsageTracker() => _instance;

  UsageTracker._internal();

  @visibleForTesting
  UsageTracker.test();

  SharedPreferences? _prefs;
  String _scope = '';
  int _scopeRevision = 0;
  int get scopeRevision => _scopeRevision;
  bool get isDeviceHistory => _scope.isEmpty;
  bool get isSessionOnly => _scope == 'spotify-session';
  String get listeningScopeLabel => isDeviceHistory
      ? 'Device-local listening history' : isSessionOnly
      ? 'Current Spotify sign-in session only' : 'This YouTube Music sign-in session on this device';

  String _key(String key) => _scope.isEmpty ? key : '$key.session.$_scope';

  void _authChanged() {
    final session = YouTubeMusicAuth().localListeningSession;
    final scope = session.isNotEmpty ? session :
        spotifySessionConnected.value ? 'spotify-session' : '';
    if (scope == _scope || _prefs == null) return;
    _persistInsights();
    unawaited(_saveTotals());
    unawaited(_save());
    _scope = scope;
    _scopeRevision++;
    _ledger.clear();
    _insightsDirty = false;
    _memberSince = '';
    _listeningSeconds = 0;
    _totalListeningSeconds = 0;
    _totalPlays = 0;
    _loadListening();
    notifyListeners();
  }

  void _loadListening() {
    // Spotify exposes no reusable account identifier; never associate one
    // Spotify account with another or with old device totals.
    if (isSessionOnly) return;
    final prefs = _prefs!;
    _totalListeningSeconds = (prefs.getInt(_key(_totalListeningKey)) ?? 0).clamp(0, 1 << 53);
    _totalPlays = (prefs.getInt(_key(_totalPlaysKey)) ?? 0).clamp(0, 1 << 53);
    if (!_detailsClearedBeforeLoad) _ledger.load(prefs.getString(_key(_insightsKey)));
    _memberSince = prefs.getString(_key(_memberSinceKey)) ?? '';
    _listeningSeconds = prefs.getString(_key(_listeningDateKey)) == _todayKey()
        ? (prefs.getInt(_key(_listeningSecondsKey)) ?? 0).clamp(0, 86400) : 0;
  }

  void _markFirstListening() {
    if (_memberSince.isNotEmpty) return;
    final now = DateTime.now();
    _memberSince = '${now.month.toString().padLeft(2, '0')}/${(now.year % 100).toString().padLeft(2, '0')}';
  }

  static const String _dateKey = 'usage_date';
  static const String _listeningDateKey = 'usage_listening_date';
  static const String _appSecondsKey = 'usage_app_seconds';
  static const String _listeningSecondsKey = 'usage_listening_seconds';
  static const String _totalListeningKey = 'usage_total_listening_seconds';
  static const String _totalPlaysKey = 'usage_total_plays';
  static const String _memberSinceKey = 'usage_member_since';
  static const String _insightsKey = 'usage_local_listening_details_v1';
  final ListeningLedger _ledger = ListeningLedger();
  Song? _activeSong;
  bool _insightsDirty = false;
  bool _insightsReady = false;
  bool _detailsClearedBeforeLoad = false;
  List<ListeningEntry> get listeningDetails => _ledger.entries;

  void clearListeningDetails() {
    if (!_insightsReady) _detailsClearedBeforeLoad = true;
    _ledger.clear();
    _scopeRevision++;
    _totalListeningSeconds = 0;
    _totalPlays = 0;
    _listeningSeconds = 0;
    _memberSince = '';
    unawaited(_saveTotals());
    unawaited(_save());
    _insightsDirty = true;
    _persistInsights();
    notifyListeners();
  }

  void _persistInsights() {
    if (!_insightsReady || !_insightsDirty || isSessionOnly || _prefs == null) return;
    final scope = _scope;
    final key = _key(_insightsKey);
    final value = _ledger.encode();
    _insightsDirty = false;
    // SharedPreferences updates its memory synchronously before persisting.
    // Capture both key and payload before the async write, so a switch cannot
    // put another listener's ledger into this listener's storage slot.
    unawaited(_prefs!.setString(key, value).then((saved) {
      if (!saved && scope == _scope) _insightsDirty = true;
    }).catchError((Object _) {
      if (scope == _scope) _insightsDirty = true;
    }));
  }

  Timer? _ticker;
  bool _initialized = false;
  bool _isPlaying = false;
  int _appSeconds = 0;
  int _listeningSeconds = 0;
  int _totalListeningSeconds = 0;
  int _totalPlays = 0;
  String _memberSince = '';
  String _currentDate = _todayKey();

  int get appSeconds => _appSeconds;
  int get listeningSeconds => _listeningSeconds;
  int get totalListeningSeconds => _totalListeningSeconds;
  int get totalListeningMinutes => _totalListeningSeconds ~/ 60;
  int get totalPlays => _totalPlays;
  String get memberSinceLabel => _memberSince;

  void recordPlay([Song? song]) {
    if (song == null || ListeningLedger.trackKey(song).isEmpty) return;
    _markFirstListening();
    _totalPlays++;
    _ledger.add(song, DateTime.now(), plays: 1);
    _insightsDirty = true;
    _persistInsights();
    unawaited(_saveTotals());
    notifyListeners();
  }

  String get formattedAppTime => formatDurationSeconds(_appSeconds);
  String get formattedListeningTime => formatDurationSeconds(_listeningSeconds);

  /// Starts the 1-second usage ticker after loading persisted daily totals.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await _load();
    YouTubeMusicAuth().addListener(_authChanged);
    spotifySessionConnected.addListener(_authChanged);
    _authChanged();
    _insightsReady = true;
    _persistInsights();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void setPlaying(bool playing, {Song? song}) {
    _isPlaying = playing && song != null && ListeningLedger.trackKey(song).isNotEmpty;
    _activeSong = _isPlaying ? song : null;
    if (!_isPlaying) {
      _persistInsights();
      unawaited(_saveTotals());
      unawaited(_save());
    }
  }

  void _onTick() {
    final today = _todayKey();
    if (today != _currentDate) {
      _currentDate = today;
      _appSeconds = 0;
      _listeningSeconds = 0;
    }

    _appSeconds++;
    if (_isPlaying) {
      _markFirstListening();
      _listeningSeconds++;
      _totalListeningSeconds++;
      final song = _activeSong;
      if (song != null) {
        _ledger.add(song, DateTime.now(), seconds: 1);
        _insightsDirty = true;
      }
    }

    if (_appSeconds % 10 == 0) {
      _save();
      unawaited(_saveTotals());
      _persistInsights();
    }
    notifyListeners();
  }

  Future<void> _load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      // Migrate the old shared calendar marker once, before it is used
      // for today's installation-wide app-running counter.
      final legacyDate = _prefs!.getString(_dateKey);
      if (!_prefs!.containsKey(_listeningDateKey) && legacyDate != null) {
        await _prefs!.setString(_listeningDateKey, legacyDate);
      }
      final session = YouTubeMusicAuth().localListeningSession;
      _scope = session.isNotEmpty ? session :
          spotifySessionConnected.value ? 'spotify-session' : '';
      _loadListening();
      _detailsClearedBeforeLoad = false;
      final today = _todayKey();
      _currentDate = today;
      _appSeconds = _prefs!.getString(_dateKey) == today
          ? _prefs!.getInt(_appSecondsKey) ?? 0 : 0;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveTotals() async {
    final prefs = _prefs;
    if (prefs == null || isSessionOnly) return;
    // Construct writes synchronously while this listener's scope is active.
    try {
      await Future.wait([
        prefs.setInt(_key(_totalListeningKey), _totalListeningSeconds),
        prefs.setInt(_key(_totalPlaysKey), _totalPlays),
        prefs.setString(_key(_memberSinceKey), _memberSince),
      ]);
    } catch (_) {}
  }

  Future<void> _save() async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await Future.wait([
        prefs.setString(_dateKey, _currentDate),
        prefs.setInt(_appSecondsKey, _appSeconds),
        if (!isSessionOnly) ...[
          prefs.setString(_key(_listeningDateKey), _currentDate),
          prefs.setInt(_key(_listeningSecondsKey), _listeningSeconds),
        ],
      ]);
    } catch (_) {}
  }

  static String _todayKey([DateTime? now]) {
    final d = now ?? DateTime.now();
    final month = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$month-$day';
  }

  static String formatDurationSeconds(int totalSeconds) {
    if (totalSeconds < 60) {
      return '${totalSeconds}s';
    }
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    if (hours > 0) {
      return '${hours}h ${minutes}m';
    }
    return '${minutes}m';
  }

  @override
  void dispose() {
    _ticker?.cancel();
    YouTubeMusicAuth().removeListener(_authChanged);
    spotifySessionConnected.removeListener(_authChanged);
    super.dispose();
  }
}
