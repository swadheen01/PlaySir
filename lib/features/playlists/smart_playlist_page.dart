import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/widgets/glass.dart';
import '../library/collection_pages.dart';

enum SmartPlaylistKind {
  favorites('Favorites', 'Songs you love', Icons.favorite_rounded),
  mostPlayed(
    'Most Played',
    'Your top tracks',
    Icons.local_fire_department_rounded,
  ),
  recentlyAdded(
    'Recently Added',
    'New in your library',
    Icons.fiber_new_rounded,
  ),
  recentlyPlayed(
    'Recently Played',
    'Your listening history',
    Icons.history_rounded,
  );

  const SmartPlaylistKind(this.title, this.subtitle, this.icon);

  final String title;
  final String subtitle;
  final IconData icon;
}

/// Auto-generated list that updates itself as stats and favorites change.
class SmartPlaylistPage extends ConsumerWidget {
  const SmartPlaylistPage({super.key, required this.kind});

  final SmartPlaylistKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(switch (kind) {
      SmartPlaylistKind.favorites => favoriteSongsProvider,
      SmartPlaylistKind.mostPlayed => mostPlayedProvider,
      SmartPlaylistKind.recentlyAdded => recentlyAddedProvider,
      SmartPlaylistKind.recentlyPlayed => recentlyPlayedProvider,
    });
    final songs = async.value ?? const <Song>[];

    if (!async.hasValue) {
      return const GlassPage(body: Center(child: CircularProgressIndicator()));
    }

    return SongCollectionPage(
      title: kind.title,
      subtitle: '${songCountLabel(songs.length)} · Auto-updated',
      songs: songs,
      art: _SmartArt(icon: kind.icon),
      placeholderIcon: kind.icon,
      numbered: kind == SmartPlaylistKind.mostPlayed,
      trailingText: kind == SmartPlaylistKind.mostPlayed
          ? (s) => s.playCount == 1 ? '1 play' : '${s.playCount} plays'
          : null,
      emptyTitle: switch (kind) {
        SmartPlaylistKind.favorites => 'No favorites yet',
        SmartPlaylistKind.mostPlayed => 'No plays counted yet',
        SmartPlaylistKind.recentlyAdded => 'No songs yet',
        SmartPlaylistKind.recentlyPlayed => 'Nothing played yet',
      },
      emptyMessage: switch (kind) {
        SmartPlaylistKind.favorites =>
          'Tap the heart on any song to add it here.',
        SmartPlaylistKind.mostPlayed =>
          'A play counts after 30 seconds (or half of a short track).',
        SmartPlaylistKind.recentlyAdded =>
          'Scan your library from the Library tab.',
        SmartPlaylistKind.recentlyPlayed =>
          'Songs you finish listening to show up here.',
      },
    );
  }
}

class _SmartArt extends StatelessWidget {
  const _SmartArt({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = (MediaQuery.sizeOf(context).width * 0.48).clamp(140.0, 210.0);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primary, scheme.tertiary],
        ),
      ),
      child: Icon(icon, size: size * 0.42, color: scheme.onPrimary),
    );
  }
}
