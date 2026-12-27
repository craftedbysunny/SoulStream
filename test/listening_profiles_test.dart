import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/listening_insights.dart';
import 'package:soulstream/services/spotify_oauth.dart';
import 'package:soulstream/services/usage_tracker.dart';
import 'package:soulstream/services/youtube_music_auth.dart';

const a = Song(id: 'a', title: 'Song A', artist: 'Artist A',
    album: 'Album A', imageUrl: '', audioUrl: '/', duration: Duration(minutes: 3));
const b = Song(id: 'b', title: 'Song B', artist: 'Artist B',
    album: 'Album B', imageUrl: '', audioUrl: '/', duration: Duration(minutes: 3));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('isolates persisted listening by local sign-in session and does not assign device history to accounts', () async {
    SharedPreferences.setMockInitialValues({
      'usage_total_listening_seconds': 120,
      'usage_total_plays': 2,
    });
    final auth = YouTubeMusicAuth();
    await auth.signOut();
    final usage = UsageTracker.test();
    await usage.init();
    addTearDown(() async {
      usage.dispose();
      updateSpotifyListenerName(null);
      await auth.signOut();
    });
    expect(usage.totalListeningSeconds, 120);
    expect(usage.totalPlays, 2);
    expect(usage.isDeviceHistory, isTrue);

    await auth.saveSession(cookie: 'SAPISID=fixture-account-one');
    expect(usage.totalListeningSeconds, 0);
    expect(usage.totalPlays, 0);
    expect(usage.listeningDetails, isEmpty);
    usage.recordPlay(a);
    usage.setPlaying(true, song: a);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    usage.setPlaying(false);
    expect(usage.totalListeningSeconds, greaterThan(0));
    expect(usage.totalPlays, 1);

    await auth.saveSession(cookie: 'SAPISID=fixture-account-two');
    expect(usage.totalListeningSeconds, 0);
    expect(usage.totalPlays, 0);
    usage.recordPlay(b);
    expect(usage.listeningDetails.single.title, 'Song B');

    await auth.saveSession(cookie: 'SAPISID=fixture-account-one');
    expect(usage.totalPlays, 1);
    expect(usage.totalListeningSeconds, greaterThan(0));
    expect(usage.listeningDetails.single.title, 'Song A');
    usage.clearListeningDetails();
    expect(usage.totalPlays, 0);
    expect(usage.totalListeningSeconds, 0);
    expect(usage.listeningDetails, isEmpty);
    await auth.signOut();
    expect(usage.totalListeningSeconds, 120);
    expect(usage.totalPlays, 2);

    updateSpotifyListenerName((name: 'one', artists: <String>[]));
    expect(usage.isSessionOnly, isTrue);
    expect(usage.totalPlays, 0);
    usage.recordPlay(a);
    expect(usage.totalPlays, 1);
    updateSpotifyListenerName(null);
    updateSpotifyListenerName((name: 'two', artists: <String>[]));
    expect(usage.totalPlays, 0);
    expect(usage.listeningDetails, isEmpty);
    updateSpotifyListenerName(null);
    expect(usage.totalPlays, 2);
  });

  test('unknown metadata is not fabricated into top artists or albums', () {
    final ledger = ListeningLedger();
    ledger.add(const Song(id: 'x', title: 'Real track', artist: 'Unknown artist',
      album: 'Unknown album', imageUrl: '', audioUrl: '/',
      duration: Duration(minutes: 1)), DateTime.now(), plays: 1, seconds: 10);
    final result = ListeningSnapshot.build(
      ledger.entries, ListeningRange.allTime, DateTime.now());
    expect(result.songs.single.name, 'Real track');
    expect(result.seconds, 10);
    expect(result.artists, isEmpty);
    expect(result.albums, isEmpty);
  });
}
