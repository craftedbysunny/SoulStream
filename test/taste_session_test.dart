import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/services/disliked_tracks.dart';
import 'package:soulstream/services/home_recommendations.dart';
import 'package:soulstream/services/soul/catalog.dart';
import 'package:soulstream/services/soul/listening_memory.dart';
import 'package:soulstream/services/soul/ranking.dart';
import 'package:soulstream/services/soul/taste.dart';
import 'soul_ranking_test.dart' show a, b, now, radio, v, profile;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await DislikedTracks.instance.ready;
  });
  const part = DayPart.evening;
  final second = v(751, 'Second', 'North');
  SoulTaste personal(ListeningMemory mem, {bool enabled = true}) => SoulTaste(
      enabled: enabled,
      part: part,
      memory: mem,
      favorites: [b.toSong()],
      history: [second.toSong(), a.toSong(), b.toSong()]);
  test('a session expires and cannot survive reload or opt-out', () async {
    final prefs = await SharedPreferences.getInstance();
    var clock = now;
    final memory = ListeningMemory(clock: () => clock);
    await memory.load(prefs);
    memory.record(a.videoId, part, completed: true);
    memory.record(second.videoId, part, completed: true);
    expect(personal(memory).sessionLead, 'north');
    expect(personal(memory, enabled: false).sessionLead, isNull);
    final saved = ListeningMemory();
    await saved.load(prefs);
    expect(saved.completed(second.videoId), 1);
    expect(personal(saved).sessionLead, isNull);
    clock = clock.add(const Duration(minutes: 30));
    expect(personal(memory).sessionLead, isNull);
    memory.record(a.videoId, part, completed: true);
    expect(personal(memory).sessionLead, isNull);
    memory.record(second.videoId, part, completed: true);
    memory.retain({second.videoId});
    expect(personal(memory).sessionLead, isNull);
    memory.clear();
    expect(memory.session, isEmpty);
  });
  test(
      'a confirmed repeat increases affinity without creating a two-song streak',
      () {
    final memory = ListeningMemory()..record(a.videoId, part, completed: true);
    final once = personal(memory).byName['north']!;
    memory.record(a.videoId, part, completed: true);
    expect(personal(memory).byName['north'], greaterThan(once));
    expect(personal(memory).sessionLead, isNull);
    memory.record(second.videoId, part, completed: true);
    memory.record(a.videoId, part, completed: false);
    expect(personal(memory).sessionLead, isNull);
    expect(personal(memory).skipIds, contains(a.videoId));
  });
  test('unattended radio cannot train itself even after a full traversal', () {
    final memory = ListeningMemory();
    final observer = ListenObserver(memory);
    for (var i = 0; i <= 60; i++) {
      observer.sample(
          id: a.videoId,
          now: now,
          position: Duration(seconds: i),
          duration: const Duration(seconds: 60),
          healthy: true,
          automatic: true,
          ended: i == 60);
    }
    expect(memory.completed(a.videoId), 0);
    expect(memory.session, isEmpty);
    expect(personal(memory).byName.containsKey('north'), isFalse);
  });
  test('Home rejects conflicting lead IDs before deduplicating titles', () {
    final wrong = v(749, 'Second', 'North', artistId: 'UCother');
    final page = homeRecommendations([
      [wrong, second]
    ], evidence: HomeEvidence(favorites: [a.toSong()]));
    expect(page.single.youtubeVideoId, second.videoId);
  });
  test('Home omits a skip and upload alias until a later finish', () {
    final memory = ListeningMemory()..record(a.videoId, part, completed: false);
    final alias = v(752, 'A seed (Official Video)', 'North - Topic');
    List<String> page() => homeRecommendations([
          [a, alias, b]
        ], evidence: HomeEvidence(history: [a.toSong()], memory: memory))
            .map((s) => s.youtubeVideoId)
            .toList();
    expect(page(), [b.videoId]);
    memory.record(a.videoId, part, completed: true);
    expect(page(), contains(a.videoId));
    expect(page().length, 2);
  });
  test(
      'explicit genre evidence helps a new artist without interpreting a bare title',
      () {
    final jazz = v(753, 'Backdrop', 'West', album: 'Jazz');
    final noise = v(754, 'Jazz', 'Option');
    final bridge = v(755, 'New', 'East', album: 'City Sessions (Jazz)');
    final conflict = v(756, 'One (Rock)', 'East', album: 'Jazz');
    expect(genreOf(noise.toSong()), isNull);
    expect(genreOf(conflict.toSong()), isNull);
    final t = profile(jazz);
    expect(t.genres['jazz'], isPositive);
    final page = SoulRanking(t, SoulMoment(now)).build([
      radio(jazz, [noise, bridge])
    ]);
    expect(page[SoulShelf.mix].first.item, bridge);
    expect(requestsFor(t, saver: true).length, lessThanOrEqualTo(2));
  });
  test('weather cannot fill a rain row with unrelated music', () {
    final report = WeatherData.fromWmoCode(
        cityName: 'Silchar', code: 61, temperature: 24, now: now);
    final tracks =
        List.generate(10, (i) => v(760 + i, 'Track $i', 'Artist $i'));
    final page = SoulRanking(
            profile(a), SoulMoment(now, report: report, permitted: true))
        .build([radio(a, tracks)]);
    expect(page[SoulShelf.weather], isEmpty);
    expect(page[SoulShelf.mix].length, greaterThanOrEqualTo(3));
  });
  test('no cross-source disclosure leaks into an earlier Home group', () {
    final clean = v(799, 'Bright', 'Artist');
    final blocked = v(799, 'Bright', 'Artist', ai: true);
    expect(
        homeRecommendations([
          [clean],
          [blocked]
        ]),
        isEmpty);
  });
}
