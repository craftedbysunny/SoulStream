import 'package:flutter/material.dart';

import '../models/playback_origin.dart';
import '../models/song.dart';
import '../services/player_manager.dart';
import '../services/player_sheet_controller.dart';
import '../services/recommendation_filter.dart';
import '../services/youtube_api_service.dart';
import '../widgets/song_tile.dart';
import 'player_screen.dart';

/// Search-backed collections, not fabricated playlists or locally generated art.
enum FestiveCollection {
  christmas('Christmas songs', 'Christmas songs'),
  winter('Winter chill', 'winter chill songs'),
  newYear('New Year', 'New Year party songs');

  const FestiveCollection(this.label, this.query);
  final String label;
  final String query;
}

typedef FestiveCatalogSearch = Future<YouTubeSearchResult> Function(String);

class FestiveCollectionScreen extends StatefulWidget {
  const FestiveCollectionScreen({
    super.key,
    required this.title,
    required this.initialCollection,
    this.searchCatalog,
    this.onPlay,
  });

  final String title;
  final FestiveCollection initialCollection;
  final FestiveCatalogSearch? searchCatalog;
  final void Function(Song, List<Song>)? onPlay;

  static Future<void> open(
    BuildContext context, {
    required bool newYear,
    FestiveCatalogSearch? searchCatalog,
  }) =>
      Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'soulstream/festive'),
        builder: (_) => FestiveCollectionScreen(
          title: newYear ? 'New Year Special' : 'Christmas Special',
          initialCollection:
              newYear ? FestiveCollection.newYear : FestiveCollection.christmas,
          searchCatalog: searchCatalog,
        ),
      ));

  @override
  State<FestiveCollectionScreen> createState() =>
      _FestiveCollectionScreenState();
}

class _FestiveCollectionScreenState extends State<FestiveCollectionScreen> {
  late final FestiveCatalogSearch _search =
      widget.searchCatalog ?? YouTubeApiService().searchCatalog;
  late FestiveCollection _selected = widget.initialCollection;
  final _loads = <FestiveCollection, Future<YouTubeSearchResult>>{};
  final _player = PlayerManager();

  Future<YouTubeSearchResult> _load(FestiveCollection collection) async {
    try {
      return await _search(collection.query)
          .timeout(const Duration(seconds: 18));
    } catch (_) {
      return const YouTubeSearchResult(error: 'Could not load music.');
    }
  }

  void _retry() {
    final request = _load(_selected);
    setState(() {
      _loads[_selected] = request;
    });
  }

  void _play(Song song, List<Song> queue) {
    if (widget.onPlay != null) {
      widget.onPlay!(song, queue);
      return;
    }
    _player.playSong(
      song,
      queue: queue,
      queueTitle: _selected.label,
      origin: PlaybackOrigin(
        OriginType.search,
        _selected.query,
        name: _selected.label,
        mode: 'song',
      ),
    );
    PlayerSheetController.instance.openOrPush(
      context,
      (_) => const PlayerScreen(),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final collection in FestiveCollection.values)
                      ChoiceChip(
                        key: ValueKey('festive_${collection.name}'),
                        label: Text(collection.label),
                        selected: _selected == collection,
                        onSelected: (_) =>
                            setState(() => _selected = collection),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: FutureBuilder<YouTubeSearchResult>(
                  key: ValueKey(_selected),
                  future: _loads.putIfAbsent(_selected, () => _load(_selected)),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: 'Loading seasonal music',
                        ),
                      );
                    }
                    final result = snapshot.data;
                    // Keep the existing music recommendation policy and real,
                    // exact catalog identity; never substitute invented songs.
                    final seen = <String>{};
                    final songs = RecommendationFilter.filterVideos(
                      result?.items ?? const [],
                    )
                        .where((item) => seen.add(item.videoId))
                        .take(12)
                        .map((item) => item.toSong())
                        .toList(growable: false);
                    if (songs.isEmpty) {
                      final unavailable =
                          snapshot.hasError || result?.error != null;
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                unavailable
                                    ? 'Could not load seasonal music. Check your connection and try again.'
                                    : 'No matching songs found.',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: _retry,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                      itemCount: songs.length,
                      itemBuilder: (context, index) => SongTile(
                        song: songs[index],
                        playerManager: _player,
                        onPlay: () => _play(songs[index], songs),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
}
