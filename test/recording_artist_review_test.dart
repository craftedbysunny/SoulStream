import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/playback_origin.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/screens/catalog_screen.dart';
import 'package:soulstream/widgets/home_recommendations.dart';
import 'package:soulstream/screens/origin_destination.dart';
import 'package:soulstream/services/youtube_api_service.dart';

Map<String, dynamic> browseCredit(String name, String id, [String type = 'MUSIC_PAGE_TYPE_ARTIST']) => {
  'text': name,
  'navigationEndpoint': {
    'browseEndpoint': {
      'browseId': id,
      'browseEndpointContextSupportedConfigs': {
        'browseEndpointContextMusicConfig': {'pageType': type},
      },
    },
  },
};

Map<String, dynamic> text(String name) => {'runs': [{'text': name}]};
Map<String, dynamic> row(String id, String name, List<Map<String, dynamic>> credits) => {
  'musicResponsiveListItemRenderer': {
    'playlistItemData': {'videoId': id},
    'overlay': {
      'musicItemThumbnailOverlayRenderer': {
        'content': {
          'musicPlayButtonRenderer': {
            'playNavigationEndpoint': {
              'watchEndpoint': {
                'videoId': id,
                'watchEndpointMusicSupportedConfigs': {
                  'watchEndpointMusicConfig': {'musicVideoType': 'MUSIC_VIDEO_TYPE_ATV'},
                },
              },
            },
          },
        },
      },
    },
    'flexColumns': [
      {'musicResponsiveListItemFlexColumnRenderer': {'text': text(name)}},
      {'musicResponsiveListItemFlexColumnRenderer': {'text': {'runs': credits}}},
    ],
    'thumbnail': {
      'musicThumbnailRenderer': {
        'thumbnail': {
          'thumbnails': [{'url': 'https://i.ytimg.com/vi/$id/hqdefault.jpg'}],
        },
      },
    },
  },
};

Map<String, dynamic> release(String id, String title, List<Map<String, dynamic>> credits) => {
  'musicTwoRowItemRenderer': {
    'title': text(title),
    'subtitle': {'runs': credits},
    'navigationEndpoint': browseCredit(title, id, 'MUSIC_PAGE_TYPE_ALBUM')['navigationEndpoint'],
  },
};

const portrait = 'https://yt3.googleusercontent.com/verified-artist-thumbnail';
const songCover = 'https://lh3.googleusercontent.com/album-cover';
const artistEntry = CatalogEntry(kind: CatalogKind.artist, name: 'Artist A', id: 'UCartistA');
const song = Song(
  id: 'fixture_song', title: 'Fixture Song', artist: 'Artist A, Artist B',
  artistCredits: [
    RecordingArtistCredit(name: 'Artist A', id: 'UCartistA'),
    RecordingArtistCredit(name: 'Artist B', id: 'UCartistB'),
  ],
  artistId: 'UCartistA', album: 'Sample album', imageUrl: songCover,
  audioUrl: 'content://media/external/audio/fixture', duration: Duration(seconds: 10),
);

Map<String, dynamic> section(String title, List<Map<String, dynamic>> rows) => {
  'musicShelfRenderer': {'title': text(title), 'contents': rows},
};

CatalogPage artistPage() {
  final own = browseCredit('Artist A', 'UCartistA');
  final other = browseCredit('Artist A', 'UCotherSameName');
  return YouTubeApiService.parseArtistPage(artistEntry, {
    'header': {
      'musicImmersiveHeaderRenderer': {
        'title': text('Artist A'),
        'navigationEndpoint': own['navigationEndpoint'],
        'thumbnail': {
          'musicThumbnailRenderer': {'thumbnail': {'thumbnails': [{'url': portrait}]}},
        },
      },
    },
    'contents': {
      'singleColumnBrowseResultsRenderer': {
        'tabs': [{
          'tabRenderer': {'selected': true, 'content': {
            'sectionListRenderer': {'contents': [
              section('Songs', [
                row('fixture0001', 'Top recording', [own]),
                row('fixture0001', 'Duplicate', [own]),
                row('fixture0002', 'Wrong same-name recording', [other]),
              ]),
              section('Latest release', [
                release('MPRElatest', 'Latest verified record', [own]),
              ]),
              section('Albums', [
                release('MPRElatest', 'Duplicate release', [own]),
                release('MPREalbum', 'Verified album', [own]),
                release('MPREwrong', 'Wrong same-name artist album', [other]),
              ]),
              section('Fans also like', [
                row('fixture0003', 'Unrelated recommendation', [own]),
                release('MPRErelated', 'Unrelated recommendation', [own]),
              ]),
            ]},
          }},
        }],
      },
    },
  });
}

class _FixtureCatalog extends YouTubeApiService {
  @override
  Future<CatalogPage> loadPage(CatalogEntry entry) async => artistPage();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('verified recording roles: singers precede producers, canonical metadata unchanged', () {
    // Official T-Series example is metadata-only. No song ID override or
    // network/media operation occurs. The role semantics are tested without
    // hard-coding artist names into production catalog code.
    const fixture = Song(id: 'credit-example', title: 'Subha Hone Na De',
      artist: 'Pritam, Mika Singh, Shefali Alvaris', album: 'Desi Boyz',
      imageUrl: '', audioUrl: '', duration: Duration.zero,
      artistCredits: [
        RecordingArtistCredit(name: 'Pritam', role: RecordingArtistRole.composer),
        RecordingArtistCredit(name: 'Mika Singh', role: RecordingArtistRole.vocalist, id: 'UCmika'),
        RecordingArtistCredit(name: 'Shefali Alvaris', role: RecordingArtistRole.vocalist, id: 'UCshefali'),
      ]);
    expect(fixture.artist, 'Pritam, Mika Singh, Shefali Alvaris');
    expect(fixture.displayArtist, 'Mika Singh, Shefali Alvaris');
    expect(fixture.displayArtistCredits.map((c) => c.id), ['UCmika', 'UCshefali']);
    expect(Song.fromJson(fixture.toJson()).displayArtist, fixture.displayArtist);
    final lead = displayedRecordingArtists(const [
      RecordingArtistCredit(name: 'Guest vocalist', role: RecordingArtistRole.vocalist),
      RecordingArtistCredit(name: 'Known lead', role: RecordingArtistRole.leadVocalist),
      RecordingArtistCredit(name: 'Producer', role: RecordingArtistRole.producer),
    ]);
    expect(lead.map((c) => c.name), ['Known lead', 'Guest vocalist']);
  });

  test('music typed artist links retain all IDs, not uploader, and preserve role-free bands', () {
    final item = YouTubeApiService.parseCatalogTracks([
      row('fixture0001', 'Fixture Song', [
        browseCredit('Artist A', 'UCartistA'),
        browseCredit('Artist & Band', 'UCband'),
        browseCredit('Label uploader', 'UCuploader', 'MUSIC_PAGE_TYPE_USER_CHANNEL'),
        browseCredit('Example album', 'MPREalbum', 'MUSIC_PAGE_TYPE_ALBUM'),
      ]),
    ]).single;
    expect(item.videoId, 'fixture0001');
    expect(item.artistCredits.map((c) => c.id), ['UCartistA', 'UCband']);
    expect(item.toSong().displayArtist, 'Artist A, Artist & Band');
    expect(item.toSong().artist, contains('Label uploader'));
    expect(item.toSong().albumId, 'MPREalbum');
    expect(Song.fromJson(item.toSong().toJson()).displayArtistCredits.map((c) => c.id),
        ['UCartistA', 'UCband']);
    final userChannel = YouTubeApiService.parseCatalogTracks([
      row('fixture0002', 'Fixture video', [
        browseCredit('Uploaded by label', 'UCupload', 'MUSIC_PAGE_TYPE_USER_CHANNEL'),
      ]),
    ]).single;
    expect(userChannel.toSong().displayArtist, 'Unknown artist');
    expect(userChannel.toSong().displayArtistCredits, isEmpty);
  });

  test('up next uses all typed recording artists, not first byline', () {
    final mix = YouTubeApiService.parseUpNextMix({
      'playlistPanelVideoRenderer': {
        'videoId': 'fixture0001', 'title': text('A track'),
        'longBylineText': {'runs': [
          browseCredit('Artist A', 'UCartistA'), {'text': ' • '},
          browseCredit('Artist B', 'UCartistB'),
        ]},
      },
    });
    expect(mix.single.displayArtist, 'Artist A, Artist B');
    expect(mix.single.toSong().displayArtistCredits.map((credit) => credit.id),
        ['UCartistA', 'UCartistB']);
    const raw = YouTubeVideoItem(videoId: 'fixture0002', title: 'Uploaded video',
        channelTitle: 'A record label', thumbnailUrl: '', artistIsUploader: true);
    expect(raw.toSong().artist, 'A record label');
    expect(raw.displayArtist, 'Unknown artist');
    expect(raw.toSong().displayArtistCredits, isEmpty);
  });

  test('exact artist page portrait and genuine scoped sections exclude recommendations', () {
    final page = artistPage();
    expect(page.entry.artwork, portrait);
    expect(page.entry.verifiedArtistArtwork, isTrue);
    expect(page.entry.isArtistCatalog, isTrue);
    expect(page.tracks.map((song) => song.id), ['yt_fixture0001']);
    expect(page.albums.map((album) => album.id), ['MPRElatest', 'MPREalbum']);
    expect(page.albums.where((album) => album.isLatestRelease).single.id, 'MPRElatest');
  });

  test('no album artwork or mismatched artist header passed as portrait', () {
    final page = YouTubeApiService.parseArtistPage(
      const CatalogEntry(kind: CatalogKind.artist, name: 'Artist A',
          id: 'UCartistA', artwork: songCover), {
        'header': {'musicImmersiveHeaderRenderer': {
          'title': text('Artist A'),
          'navigationEndpoint': browseCredit('Artist A', 'UCwrong')['navigationEndpoint'],
          'thumbnail': {'thumbnails': [{'url': portrait}]},
        }},
      },
    );
    expect(page.entry.artwork, isEmpty);
    expect(page.entry.verifiedArtistArtwork, isFalse);
  });

  testWidgets('tap selects each real singer identity, not the current cover', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => CatalogScreen.forSong(context, song, artist: true),
          child: const Text('Open artist'))))));
    await tester.tap(find.text('Open artist'));
    await tester.pumpAndSettle();
    expect(find.text('Artists'), findsOneWidget);
    expect(find.text('Artist A'), findsOneWidget);
    expect(find.text('Artist B'), findsOneWidget);
    await tester.tap(find.text('Artist B'));
    await tester.pumpAndSettle();
    final page = tester.widget<CatalogScreen>(find.byType(CatalogScreen));
    expect(page.entry.id, 'UCartistB');
    expect(page.entry.name, 'Artist B');
    expect(page.entry.artwork, isEmpty);
    expect(find.text('Artist B'), findsOneWidget);
    expect(find.byIcon(Icons.person), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('artist page shows authentic section headings and distinct no-cover avatar', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final page = artistPage();
    // No real network image retrieval in tests: blank the verified URI solely
    // for widget layout exercise; provenance is covered separately above.
    const neutralArtist = CatalogEntry(kind: CatalogKind.artist,
        name: 'Artist A', id: 'UCartistA', isArtistCatalog: true);
    final neutral = (entry: neutralArtist, tracks: page.tracks, albums: page.albums);
    await tester.pumpWidget(MaterialApp(home: CatalogScreen(
        entry: artistEntry, initialPage: neutral)));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.person), findsOneWidget);
    expect(find.text('Top songs'), findsOneWidget);
    expect(find.byType(HomeSongMixRows), findsOneWidget);
    expect(find.text('Top recording'), findsOneWidget);
    final rail = tester.widget<HomeSongMixRows>(find.byType(HomeSongMixRows));
    expect(rail.tracks.map((song) => song.id), page.tracks.map((song) => song.id));
    await tester.scrollUntilVisible(find.text('Latest verified record'), 120,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Latest release'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Top songs')).dy,
        lessThan(tester.getTopLeft(find.text('Latest release')).dy));
    await tester.scrollUntilVisible(find.text('Verified album'), 120,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Albums & releases'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('return-to-artist destination uses real artist metadata, not first track art', () async {
    final result = await OriginDestination.resolve(
      const PlaybackOrigin(OriginType.artist, 'UCartistA', name: 'Artist A'),
      canReturn: (_) => true, playlistExists: (_) => false,
      mixExists: (_) => false, catalog: _FixtureCatalog(),
    );
    final page = result!.page as CatalogScreen;
    expect(page.entry.artwork, portrait);
    expect(page.entry.verifiedArtistArtwork, isTrue);
    expect(page.initialPage!.entry.artwork, portrait);
  });
}
