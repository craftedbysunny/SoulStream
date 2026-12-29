import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/screens/catalog_screen.dart';
import 'package:soulstream/screens/library_screen.dart';
import 'package:soulstream/screens/player_screen.dart';
import 'package:soulstream/screens/explore_playlists_screen.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/youtube_api_service.dart';
import 'package:soulstream/widgets/page_cover_art.dart';

void main() {
  final prefs = AppPreferences.instance;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await prefs.init();
  });

  testWidgets('Album artwork reaches both page edges only when enabled', (tester) async {
    const album = CatalogEntry(kind: CatalogKind.album, name: 'Album fixture');
    await tester.pumpWidget(const MaterialApp(home: CatalogScreen(
      entry: album, initialPage: (entry: album, tracks: <Song>[], albums: <CatalogEntry>[]),
    )));
    await tester.pump();
    expect(find.byType(PageCoverArt), findsNothing);
    expect(tester.getSize(find.byType(CatalogArtwork)).width, 168);
    await prefs.setFullScreenPageArtwork(true);
    await tester.pump();
    final cover = find.byType(PageCoverArt);
    expect(cover, findsOneWidget);
    expect(tester.getTopLeft(cover).dx, 0);
    expect(tester.getSize(cover).width, tester.getSize(find.byType(Scaffold)).width);
    expect(find.text('Album fixture'), findsOneWidget);
  });

  testWidgets('Artist artwork is unaffected by album and playlist setting', (tester) async {
    const artist = CatalogEntry(kind: CatalogKind.artist, name: 'Artist fixture');
    await prefs.setFullScreenPageArtwork(true);
    await tester.pumpWidget(const MaterialApp(home: CatalogScreen(
      entry: artist, initialPage: (entry: artist, tracks: <Song>[], albums: <CatalogEntry>[]),
    )));
    await tester.pump();
    expect(find.byType(PageCoverArt), findsNothing);
    expect(tester.getSize(find.byType(CatalogArtwork)).width, 168);
  });

  testWidgets('Catalog playlist retains track rows when header switches on', (tester) async {
    await tester.pumpWidget(MaterialApp(home: PlaylistTracksScreen(
      catalog: YouTubeApiService(),
      playlist: const (id: 'test', title: 'Playlist fixture', subtitle: '', artwork: ''),
      initialTracks: const YouTubeSearchResult(items: [
        YouTubeVideoItem(
          videoId: 'coverfixture', title: 'Track fixture', channelTitle: 'Artist',
          thumbnailUrl: 'not-a-network-image',
        ),
      ]),
    )));
    await tester.pump();
    expect(find.byType(PageCoverArt), findsNothing);
    expect(find.text('Track fixture'), findsOneWidget);
    await prefs.setFullScreenPageArtwork(true);
    await tester.pump();
    final cover = find.byType(PageCoverArt);
    expect(tester.getTopLeft(cover).dx, 0);
    expect(tester.getSize(cover).width, tester.getSize(find.byType(Scaffold)).width);
    expect(find.text('Track fixture'), findsOneWidget);
  });

  Song fixture(int index) => Song(
    id: 'navigation-fixture-$index', title: 'Fixture track $index',
    artist: 'Fixture artist', album: 'Navigation album',
    imageUrl: '', audioUrl: 'content://media/external/audio/$index',
    duration: const Duration(seconds: 120),
  );

  testWidgets('Album selection opens player without removing catalog or scroll position',
      (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    const album = CatalogEntry(kind: CatalogKind.album, name: 'Navigation album');
    final tracks = List.generate(15, fixture);
    Song? selected;
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator,
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'soulstream/catalog'),
          builder: (_) => CatalogScreen(
            entry: album, initialPage: (entry: album, tracks: tracks, albums: <CatalogEntry>[]),
            playSelectionForTesting: (song, _) => selected = song,
          ),
        )), child: const Text('Open album'),
      )))));
    await tester.tap(find.text('Open album'));
    await tester.pumpAndSettle();
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Fixture track 14'), 200, scrollable: list);
    final position = tester.state<ScrollableState>(list).position;
    final before = position.pixels;
    await tester.tap(find.text('Fixture track 14'));
    await tester.pumpAndSettle();
    expect(selected, tracks.last);
    expect(find.byType(PlayerScreen), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byType(CatalogScreen), findsOneWidget);
    expect(tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels,
        closeTo(before, 1));
    expect(find.text('Fixture track 14'), findsOneWidget);
  });

  testWidgets('Last liked song clears the floating mini player and remains accessible',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    tester.view.padding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetPadding);
    final tracks = List.generate(20, fixture);
    Song? selected;
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav,
      builder: (context, child) => Stack(children: [
        child!,
        const Positioned(left: 0, right: 0, bottom: 114, height: 70,
          child: AbsorbPointer(child: ColoredBox(color: Colors.black))),
      ]),
      home: LikedSongsScreen(songsForTesting: tracks,
        playForTesting: (song) => selected = song),
    ));
    await tester.pump();
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Fixture track 19'), 200,
        scrollable: scrollable);
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    final last = find.text('Fixture track 19');
    expect(tester.getBottomRight(last).dy, lessThan(616));
    expect(last.hitTestable(), findsOneWidget);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(selected, tracks.last);
    expect(find.byType(PlayerScreen), findsOneWidget);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byType(LikedSongsScreen), findsOneWidget);
    expect(last.hitTestable(), findsOneWidget);
  });
}
