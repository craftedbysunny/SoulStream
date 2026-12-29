import 'package:flutter/material.dart';
import '../widgets/glass_overlays.dart';

import '../models/song.dart';
import '../models/playback_origin.dart';
import '../services/app_preferences.dart';
import '../services/download_service.dart';
import '../widgets/page_cover_art.dart';
import '../services/player_manager.dart';
import '../services/player_sheet_controller.dart';
import 'player_screen.dart';
import '../services/youtube_api_service.dart';
import '../widgets/song_tile.dart';
import '../widgets/home_recommendations.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key, required this.entry, this.seed, this.initialPage,
    this.playSelectionForTesting});
  @visibleForTesting
  final void Function(Song song, bool wholeCollection)? playSelectionForTesting;
  final CatalogPage? initialPage;
  final CatalogEntry entry;
  final Song? seed;

  static Future<void> open(BuildContext context, CatalogEntry entry, {Song? seed}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'soulstream/catalog'),
      builder: (_) => CatalogScreen(entry: entry, seed: seed),
    ));
  }

  /// Navigate using the exact recording-specific artist identities. Never
  /// split a band name by punctuation or attach a song cover to an artist.
  static Future<void> forSong(BuildContext context, Song song,
      {required bool artist}) async {
    if (!artist) {
      return open(context, CatalogEntry(
        kind: CatalogKind.album, name: song.album,
        // Keep legacy album lookup behavior; the singer selector below
        // uses structured identities instead of splitting display text.
        artist: song.artist.split(RegExp(r', | & | feat\.? ', caseSensitive: false))
            .firstOrNull ?? song.artist,
        id: song.albumId, artwork: song.imageUrl,
      ), seed: song);
    }
    final credits = song.displayArtistCredits;
    if (credits.isEmpty) return;
    RecordingArtistCredit? choice = credits.first;
    if (credits.length > 1) {
      choice = await showSoulGlassSheet<RecordingArtistCredit>(
        context: context, useRootNavigator: true, showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 8),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Text('Artists', style: TextStyle(
                    fontSize: 21, fontWeight: FontWeight.w800)),
              ),
              for (final candidate in credits)
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                  title: Text(candidate.name),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(sheet).pop(candidate),
                ),
            ],
          ),
        ),
      );
      if (choice == null || !context.mounted) return;
    }
    if (!context.mounted) return;
    await open(context, CatalogEntry(
      kind: CatalogKind.artist, name: choice.name,
      artist: choice.name, id: choice.id,
      // Seed artwork belongs to the song or album, not to this artist.
    ), seed: song);
  }

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final player = PlayerManager();
  final api = YouTubeApiService();
  late Future<CatalogPage> page = widget.initialPage == null ? _load() : Future.value(widget.initialPage!);

  String normal(String s) => s.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');

  Future<CatalogPage> _load() async {
    var entry = widget.entry;
    final artist = entry.kind == CatalogKind.artist;
    final seed = widget.seed;
    final local = seed != null && (seed.isLocalDevice || seed.isAsset);
    if (!local) {
      try {
        if (entry.id.isEmpty) {
          final query = artist ? entry.name : '${entry.name} ${entry.artist}';
          final matches = await api.searchEntries(query, entry.kind);
          final exact = matches.where((e) => normal(e.name) == normal(entry.name) &&
              (artist || entry.artist.isEmpty || e.artist.isEmpty ||
              normal(e.artist).contains(normal(entry.artist))));
          if (artist && seed != null) {
            // Without a canonical artist ID we cannot resolve two artists
            // with the same name. Keep the in-app page seeded with this song.
            final byId = {for (final match in exact)
              if (match.id.isNotEmpty) match.id: match};
            entry = byId.length == 1 ? byId.values.single : entry;
          } else {
            entry = exact.firstOrNull ?? entry;
          }
        }
        if (entry.id.isNotEmpty) {
          final result = await api.loadPage(entry);
          if (result.tracks.isNotEmpty || result.albums.isNotEmpty) return result;
          if (artist) {
            entry = CatalogEntry(kind: result.entry.kind, name: result.entry.name,
                id: result.entry.id, artwork: result.entry.artwork,
                artist: result.entry.artist, subtitle: result.entry.subtitle,
                verifiedArtistArtwork: result.entry.verifiedArtistArtwork);
          }
        }
      } catch (_) {
        // Keep known songs playable offline.
      }
    }
    final songs = <String, Song>{};
    for (final song in [if (seed != null) seed, ...player.queue, ...player.history,
        ...player.favorites, ...DownloadService().downloads]) {
      final names = song.displayArtistCredits.map((credit) => normal(credit.name));
      final matches = artist
          ? (entry.id.isNotEmpty
              ? song.displayArtistCredits.any((credit) => credit.id == entry.id)
              : names.contains(normal(entry.name)))
          : normal(song.album) == normal(entry.name) &&
            (entry.artist.isEmpty || normal(song.displayArtist) == normal(entry.artist) ||
                names.contains(normal(entry.artist)));
      if (matches || (!artist && song == seed)) {
        songs.putIfAbsent(song.id, () => song);
      }
    }
    return (entry: entry, tracks: songs.values.toList(), albums: <CatalogEntry>[]);
  }

  void _retry() => setState(() => page = _load());

  @override
  Widget build(BuildContext context) {
    final artist = widget.entry.kind == CatalogKind.artist;
    return Scaffold(
      backgroundColor: const Color(0xff0c0c10),
      appBar: AppBar(backgroundColor: Colors.transparent, title: Text(artist ? 'Artist' : 'Album'),
        actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _retry)]),
      body: SafeArea(child: FutureBuilder<CatalogPage>(
        future: page, builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: TextButton(onPressed: _retry, child: const Text('Retry')));
          }
          final data = snapshot.data;
          if (data == null) return const Center(child: CircularProgressIndicator());
          final entry = data.entry;
          final tracks = data.tracks;
          final latest = data.albums.where((album) => album.isLatestRelease).toList();
          final albums = data.albums.where((album) => !album.isLatestRelease).toList();
          Widget releases(String label, List<CatalogEntry> items) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 22),
              Text(label, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              SizedBox(height: 168, child: ListView.separated(
                scrollDirection: Axis.horizontal, itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (context, i) {
                  final album = items[i];
                  return InkWell(onTap: () => CatalogScreen.open(context, album),
                    child: SizedBox(width: 116, child: Column(children: [
                      CatalogArtwork(album, size: 116),
                      const SizedBox(height: 6),
                      Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (album.subtitle.isNotEmpty)
                        Text(album.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: Colors.white60)),
                    ])));
                })),
            ],
          );
          Widget latestReleaseCard(CatalogEntry release) {
            final accent = Theme.of(context).colorScheme.primary;
            return InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => CatalogScreen.open(context, release),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .065),
                  border: Border.all(color: accent.withValues(alpha: .12)),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(children: [
                  CatalogArtwork(release, size: 76),
                  const SizedBox(width: 14),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(release.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      if (release.subtitle.isNotEmpty)
                        Text(release.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: Colors.white60)),
                    ],
                  )),
                  const Icon(Icons.chevron_right_rounded),
                ]),
              ),
            );
          }
          void play(Song song, {bool wholeCollection = false}) {
            final testPlay = widget.playSelectionForTesting;
            if (testPlay != null) {
              testPlay(song, wholeCollection);
            } else {
              player.playSong(song, queue: wholeCollection ? tracks : null,
                queueTitle: entry.name,
                origin: PlaybackOrigin(artist ? OriginType.artist : OriginType.album,
                    entry.id, name: entry.name));
            }
            // Present Now Playing above the catalog; never discard its route.
            PlayerSheetController.instance.openOrPush(
              context, (_) => const PlayerScreen(),
            );
          }
          final prefs = AppPreferences.instance;
          return ListenableBuilder(
            listenable: Listenable.merge([player, prefs]),
            builder: (context, _) {
              final wideCover = !artist && prefs.fullScreenPageArtwork;
              return ListView(
                padding: EdgeInsets.only(top: wideCover ? 0 : 12, bottom: 40),
                children: [
                  if (wideCover)
                    PageCoverArt(url: entry.artwork, seed: entry.name)
                  else
                    Center(child: CatalogArtwork(entry, size: 168)),
                  ...<Widget>[
                    const SizedBox(height: 16),
                    Text(entry.name, textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w800)),
                    if (entry.subtitle.isNotEmpty || (!artist && entry.artist.isNotEmpty))
                      Padding(padding: const EdgeInsets.only(top: 6),
                        child: Text(entry.subtitle.isEmpty ? entry.artist : entry.subtitle,
                          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60))),
                    if (tracks.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Center(child: FilledButton.icon(onPressed: () => play(tracks.first, wholeCollection: true),
                        icon: const Icon(Icons.play_arrow_rounded), label: const Text('Play all'))),
                    ],
                    if (artist && tracks.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(entry.isArtistCatalog ? 'Top songs' : 'Known songs', style: const TextStyle(
                            fontSize: 19, fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(height: 10),
                      HomeSongMixRows(
                        tracks: tracks,
                        onTap: (song) => play(song),
                        onMore: (song) => SongTile.showMenu(context, song: song, playerManager: player),
                        onMoreAnchored: (song, anchor) => SongTile.showMenu(context,
                            song: song, playerManager: player, anchor: anchor),
                      ),
                    ],
                    if (artist && latest.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Latest release', style: TextStyle(
                            fontSize: 19, fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(height: 10),
                      for (final release in latest) ...[
                        latestReleaseCard(release),
                        const SizedBox(height: 8),
                      ],
                    ],
                    if (albums.isNotEmpty)
                      releases(artist ? 'Albums & releases' : 'Albums', albums),
                    const SizedBox(height: 16),
                    if (tracks.isEmpty) Center(child: TextButton(onPressed: _retry,
                      child: const Text('No tracks loaded · Retry'))),
                    if (!artist)
                      for (final song in tracks)
                        SongTile(song: song, playerManager: player, onPlay: () => play(song)),
                  ].map((child) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: child,
                  )),
                ],
              );
            },
          );
        },
      )),
    );
  }
}

class CatalogArtwork extends StatelessWidget {
  const CatalogArtwork(this.entry, {super.key, this.size = 54});
  final CatalogEntry entry;
  final double size;

  @override
  Widget build(BuildContext context) {
    final artist = entry.kind == CatalogKind.artist;
    final fallback = ColoredBox(color: const Color(0xff272630),
      child: Icon(artist ? Icons.person : Icons.album, size: size * .5, color: Colors.white60));
    return SizedBox.square(dimension: size, child: ClipRRect(
      borderRadius: BorderRadius.circular(artist ? size / 2 : size * .1),
      child: entry.artwork.isEmpty || (artist && !entry.verifiedArtistArtwork)
          ? fallback : Image.network(entry.artwork,
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback),
    ));
  }
}

class CatalogTile extends StatelessWidget {
  const CatalogTile(this.entry, {super.key});
  final CatalogEntry entry;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: CatalogArtwork(entry),
    title: Text(entry.name, style: const TextStyle(fontWeight: FontWeight.bold),
        maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(entry.subtitle.isNotEmpty ? entry.subtitle :
        entry.kind == CatalogKind.artist ? 'Artist' : 'Album',
        maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: const Icon(Icons.chevron_right, color: Colors.white60),
    onTap: () => CatalogScreen.open(context, entry),
  );
}
