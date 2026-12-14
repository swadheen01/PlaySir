import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/models.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';
import '../player/playback_actions.dart';
import 'collection_pages.dart';
import 'library_providers.dart';
import 'library_screen.dart';
import 'widgets/song_tile.dart';

/// Instant search across songs, albums and artists (filters as you type).
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _matches(String haystack, List<String> tokens) =>
      tokens.every(haystack.contains);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = _query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    final allSongs = ref.watch(librarySongsProvider).value ?? const <Song>[];
    final songs = tokens.isEmpty
        ? const <Song>[]
        : allSongs
              .where((s) => _matches(s.searchKey, tokens))
              .take(150)
              .toList();
    final albums = tokens.isEmpty
        ? const <Album>[]
        : ref
              .watch(albumsProvider)
              .where(
                (a) => _matches('${a.title} ${a.artist}'.toLowerCase(), tokens),
              )
              .take(20)
              .toList();
    final artists = tokens.isEmpty
        ? const <Artist>[]
        : ref
              .watch(artistsProvider)
              .where((a) => _matches(a.name.toLowerCase(), tokens))
              .take(20)
              .toList();
    final playback = ref.read(playbackActionsProvider);
    final nothing =
        tokens.isNotEmpty && songs.isEmpty && albums.isEmpty && artists.isEmpty;

    return GlassPage(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  GlassIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: (v) => setState(() => _query = v),
                      decoration: InputDecoration(
                        hintText: 'Songs, albums, artists',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _controller.clear();
                                  setState(() => _query = '');
                                },
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: tokens.isEmpty
                  ? const GlassMessage(
                      icon: Icons.search_rounded,
                      title: 'Find your music',
                      message: 'Results appear as you type.',
                    )
                  : nothing
                  ? GlassMessage(
                      icon: Icons.search_off_rounded,
                      title: 'No results',
                      message: 'Nothing matches "$_query".',
                    )
                  : CustomScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        if (artists.isNotEmpty) ...[
                          const SliverToBoxAdapter(
                            child: SectionHeader('Artists'),
                          ),
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: 112,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                itemCount: artists.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 14),
                                itemBuilder: (context, i) {
                                  final a = artists[i];
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => ArtistPage(artist: a),
                                      ),
                                    ),
                                    child: SizedBox(
                                      width: 80,
                                      child: Column(
                                        children: [
                                          Artwork(
                                            path: a.artPath,
                                            size: 72,
                                            circle: true,
                                            icon: Icons.person_rounded,
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            a.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelMedium,
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                        if (albums.isNotEmpty) ...[
                          const SliverToBoxAdapter(
                            child: SectionHeader('Albums'),
                          ),
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: 196,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                itemCount: albums.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 12),
                                itemBuilder: (context, i) =>
                                    AlbumCard(album: albums[i], width: 146),
                              ),
                            ),
                          ),
                        ],
                        if (songs.isNotEmpty) ...[
                          SliverToBoxAdapter(
                            child: SectionHeader('Songs (${songs.length})'),
                          ),
                          SliverFixedExtentList(
                            itemExtent: SongTile.height,
                            delegate: SliverChildBuilderDelegate(
                              (context, i) => SongTile(
                                song: songs[i],
                                onTap: () =>
                                    playback.playSongs(songs, index: i),
                              ),
                              childCount: songs.length,
                            ),
                          ),
                        ],
                        SliverToBoxAdapter(
                          child: SizedBox(height: shellBottomPadding(context)),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
