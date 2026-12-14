import 'dart:math';

import 'package:just_audio/just_audio.dart';

/// A [ShuffleOrder] that keeps the play order predictable while shuffled.
///
/// just_audio's [DefaultShuffleOrder] drops inserted items at random positions,
/// which breaks "Play Next" and drag-to-reorder when shuffle is on. This order:
///
/// * appends newly added items to the end of the play order ("Add to Queue"),
/// * or, when [placeNextInsertAt] was called first, inserts them at that exact
///   play-order position ("Play Next", reordering a shuffled queue).
///
/// The handler owns one instance per loaded queue and passes it to
/// [AudioPlayer.setAudioSources], so every insert/move/remove flows through here
/// and the resulting order is pushed to the native player by just_audio.
class QueueShuffleOrder extends ShuffleOrder {
  /// With [shuffleOnLoadAround] set, the first batch of items (the queue being
  /// loaded) is shuffled straight away with that item first. The shuffled
  /// order then travels to the native player together with the load, which
  /// is the only reliable way to hand just_audio's Android player a new order
  /// for the whole queue.
  QueueShuffleOrder({Random? random, this._shuffleOnLoadAround})
    : _random = random ?? Random();

  final Random _random;
  int? _pendingPosition;
  int? _shuffleOnLoadAround;

  @override
  final List<int> indices = <int>[];

  /// Makes the next [insert] place its items starting at play-order [position].
  ///
  /// The hint is consumed by that single insert.
  void placeNextInsertAt(int position) => _pendingPosition = position;

  @override
  void shuffle({int? initialIndex}) {
    if (indices.length <= 1) return;
    indices.shuffle(_random);
    if (initialIndex == null) return;
    // Keep the current track at the head so shuffling never skips it.
    final swapPos = indices.indexOf(initialIndex);
    if (swapPos <= 0) return;
    indices[swapPos] = indices[0];
    indices[0] = initialIndex;
  }

  @override
  void insert(int index, int count) {
    final loadShuffle = _shuffleOnLoadAround;
    if (indices.isEmpty && loadShuffle != null) {
      _shuffleOnLoadAround = null;
      _pendingPosition = null;
      indices.addAll(List<int>.generate(count, (i) => index + i));
      shuffle(initialIndex: loadShuffle);
      return;
    }
    for (var i = 0; i < indices.length; i++) {
      if (indices[i] >= index) indices[i] += count;
    }
    final position = (_pendingPosition ?? indices.length).clamp(
      0,
      indices.length,
    );
    _pendingPosition = null;
    indices.insertAll(position, List<int>.generate(count, (i) => index + i));
  }

  @override
  void removeRange(int start, int end) {
    final count = end - start;
    indices.removeWhere((i) => i >= start && i < end);
    for (var i = 0; i < indices.length; i++) {
      if (indices[i] >= end) indices[i] -= count;
    }
  }

  @override
  void clear() {
    indices.clear();
    _pendingPosition = null;
  }
}
