import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:playsir/core/audio/equalizer_controller.dart';
import 'package:playsir/core/audio/queue_shuffle_order.dart';
import 'package:playsir/core/database/song_repository.dart';
import 'package:playsir/core/utils/duration_format.dart';

void main() {
  group('QueueShuffleOrder', () {
    QueueShuffleOrder build(int count) =>
        QueueShuffleOrder(random: Random(7))..insert(0, count);

    test('initial insert keeps loading order', () {
      expect(build(4).indices, [0, 1, 2, 3]);
    });

    test('load-time shuffle starts with the chosen song', () {
      final order = QueueShuffleOrder(random: Random(3), shuffleOnLoadAround: 4)
        ..clear()
        ..insert(0, 12);
      expect(order.indices.first, 4);
      expect(order.indices.toSet(), Set<int>.from(List.generate(12, (i) => i)));
      expect(order.indices, isNot(List.generate(12, (i) => i)));
      // Later inserts behave normally (appended to the play order).
      order.insert(12, 1);
      expect(order.indices.last, 12);
    });

    test('a no-op move keeps the shuffled order', () {
      final order = build(8)..shuffle(initialIndex: 3);
      final before = List.of(order.indices);
      order
        ..placeNextInsertAt(before.indexOf(5))
        ..removeRange(5, 6)
        ..insert(5, 1);
      expect(order.indices, before);
    });

    test('shuffle keeps the current item first', () {
      final order = build(10)..shuffle(initialIndex: 6);
      expect(order.indices.first, 6);
      expect(order.indices.toSet(), Set<int>.from(List.generate(10, (i) => i)));
    });

    test('append goes to the end of the play order', () {
      final order = build(5)..shuffle(initialIndex: 2);
      order.insert(5, 2);
      expect(order.indices.sublist(5), [5, 6]);
    });

    test('play next lands right after the current item', () {
      final order = build(6)..shuffle(initialIndex: 3);
      // Simulates handler.playNext: insert at sequence index current + 1.
      final playPos = order.indices.indexOf(3);
      order
        ..placeNextInsertAt(playPos + 1)
        ..insert(4, 1);
      expect(order.indices[playPos], 3);
      expect(order.indices[playPos + 1], 4);
      expect(order.indices.length, 7);
    });

    test('move in place repositions within the play order', () {
      final order = build(5)..shuffle(initialIndex: 0);
      final before = List<int>.of(order.indices);
      final moved = before[1];
      // Simulates handler.moveQueueItem(1, 3) while shuffled.
      order
        ..removeRange(moved, moved + 1)
        ..placeNextInsertAt(3)
        ..insert(moved, 1);
      final expected = List<int>.of(before)
        ..removeAt(1)
        ..insert(3, moved);
      expect(order.indices, expected);
    });

    test('removeRange drops and reindexes', () {
      final order = build(5)..removeRange(1, 3);
      expect(order.indices, [0, 1, 2]);
    });
  });

  group('Equalizer presets', () {
    test('exact reference frequencies return the preset value', () {
      final rock = equalizerPresets['Rock']!;
      expect(presetGainAt(rock, 60), closeTo(5, 1e-9));
      expect(presetGainAt(rock, 14000), closeTo(4, 1e-9));
    });

    test('in-between bands interpolate on a log scale', () {
      final bass = equalizerPresets['Bass boost']!;
      final mid = presetGainAt(bass, 117.5); // ~geometric middle of 60..230
      expect(mid, inExclusiveRange(4, 6));
      expect(presetGainAt(bass, 20), closeTo(6, 1e-9)); // clamped below range
    });
  });

  test('stats day keys are zero padded', () {
    expect(SongRepository.dayKey(DateTime(2026, 3, 7)), '2026-03-07');
  });

  group('Duration formatting', () {
    test('timestamps', () {
      expect(const Duration(seconds: 187).toTimestamp(), '3:07');
      expect(
        const Duration(hours: 1, minutes: 2, seconds: 9).toTimestamp(),
        '1:02:09',
      );
      expect(const Duration(seconds: -5).toTimestamp(), '0:00');
    });

    test('listening totals', () {
      expect(const Duration(minutes: 45).toListeningTotal(), '45m');
      expect(
        const Duration(hours: 3, minutes: 12).toListeningTotal(),
        '3h 12m',
      );
      expect(
        const Duration(hours: 1204, minutes: 5).toListeningTotal(),
        '1,204h 5m',
      );
    });
  });
}
