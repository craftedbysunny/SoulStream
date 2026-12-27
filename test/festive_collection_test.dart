import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/festive_motion/festive_atmosphere_host.dart';
import 'package:soulstream/festive_motion/festive_scene_config.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/screens/festive_collection_screen.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/solstice_integration.dart';

const christmasFixture = YouTubeVideoItem(
  videoId: 'fixture0001',
  title: 'Christmas fixture',
  channelTitle: 'Fixture artist',
  thumbnailUrl: 'fixture-art',
  duration: Duration(minutes: 3),
  album: 'Fixture album',
);
const winterFixture = YouTubeVideoItem(
  videoId: 'fixture0002',
  title: 'Winter fixture',
  channelTitle: 'Fixture artist',
  thumbnailUrl: 'fixture-art',
  duration: Duration(minutes: 3),
  album: 'Fixture album',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'actual seasonal badge opens collection; loads selected section only, dedupes and retries',
      (tester) async {
    final requests = <String>[];
    final christmas = Completer<YouTubeSearchResult>();
    var winterAttempts = 0;

    Future<YouTubeSearchResult> search(String query) async {
      requests.add(query);
      if (query == FestiveCollection.christmas.query) return christmas.future;
      if (query == FestiveCollection.winter.query) {
        winterAttempts++;
        if (winterAttempts == 1) {
          return const YouTubeSearchResult(error: 'test unavailable');
        }
        return const YouTubeSearchResult(items: [winterFixture]);
      }
      return const YouTubeSearchResult();
    }

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      builder: (_, child) => FestiveAtmosphereHost(
        state: FestiveSeasonState.christmasFull,
        manual: true,
        showBackdropSnow: false,
        showForegroundSnow: false,
        child: child!,
      ),
      home: Scaffold(
          body: Center(child: SolsticeSeasonBadge(searchCatalog: search))),
    ));
    expect(requests, isEmpty);
    await tester.tap(find.text('Christmas Special'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(FestiveCollectionScreen), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(requests, [FestiveCollection.christmas.query]);
    christmas.complete(const YouTubeSearchResult(items: [
      christmasFixture,
      christmasFixture,
      YouTubeVideoItem(
          videoId: 'fixture0003',
          title: 'Unverified video',
          channelTitle: 'Unverified',
          thumbnailUrl: 'fixture-art'),
    ]));
    await tester.pumpAndSettle();
    expect(find.text('Christmas fixture'), findsOneWidget);
    expect(find.text('Unverified video'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('festive_winter')));
    await tester.pumpAndSettle();
    expect(find.text('Christmas fixture'), findsNothing);
    expect(
        find.textContaining('Could not load seasonal music'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Winter fixture'), findsOneWidget);
    expect(winterAttempts, 2);

    await tester.tap(find.byKey(const ValueKey('festive_newYear')));
    await tester.pumpAndSettle();
    expect(find.text('No matching songs found.'), findsOneWidget);
    expect(requests, [
      FestiveCollection.christmas.query,
      FestiveCollection.winter.query,
      FestiveCollection.winter.query,
      FestiveCollection.newYear.query
    ]);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(SolsticeSeasonBadge), findsOneWidget);
    expect(find.byType(FestiveCollectionScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'new year badge starts New Year section and track tap preserves exact catalog ID',
      (tester) async {
    String? query;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      builder: (_, child) => FestiveAtmosphereHost(
        state: FestiveSeasonState.newYearPeak,
        manual: true,
        showBackdropSnow: false,
        showForegroundSnow: false,
        child: child!,
      ),
      home: Scaffold(body: Center(child: SolsticeSeasonBadge(
        searchCatalog: (value) async {
          query = value;
          return const YouTubeSearchResult();
        },
      ))),
    ));
    await tester.tap(find.text('New Year Special'));
    await tester.pumpAndSettle();
    expect(query, FestiveCollection.newYear.query);
    expect(find.text('No matching songs found.'), findsOneWidget);

    // Dispose the actual New Year route before constructing a fresh test app.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    Song? selected;
    List<Song>? queue;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: FestiveCollectionScreen(
        title: 'Christmas Special',
        initialCollection: FestiveCollection.christmas,
        searchCatalog: (_) async =>
            const YouTubeSearchResult(items: [christmasFixture]),
        onPlay: (song, songs) {
          selected = song;
          queue = songs;
        },
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Christmas fixture'));
    await tester.pump();
    expect(selected?.youtubeVideoId, christmasFixture.videoId);
    expect(queue?.single.youtubeVideoId, christmasFixture.videoId);
    expect(tester.takeException(), isNull);
  });
}
