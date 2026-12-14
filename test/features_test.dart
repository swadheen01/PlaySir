import 'package:flutter_test/flutter_test.dart';
import 'package:playsir/core/database/backup_service.dart';
import 'package:playsir/core/database/models.dart';
import 'package:playsir/features/library/duplicates_page.dart';
import 'package:playsir/features/library/hidden_folders_page.dart';
import 'package:playsir/features/player/sheets/speed_sheet.dart';
import 'package:playsir/features/ringtone/ringtone_cutter_page.dart';
import 'package:playsir/features/stats/charts_page.dart';
import 'package:playsir/features/stats/history_page.dart';

Song _song(
  int id,
  String title, {
  String? artist,
  int durationMs = 200000,
  int fileSize = 0,
  int playCount = 0,
  String folder = '/storage/emulated/0/Music',
}) => Song(
  id: id,
  path: '$folder/$title-$id.mp3',
  title: title,
  artist: artist,
  durationMs: durationMs,
  folder: folder,
  dateAdded: DateTime(2026, 1, id),
  fileSize: fileSize,
  playCount: playCount,
);

void main() {
  group('findDuplicates', () {
    test('groups the same title and artist with nearly equal length', () {
      final groups = findDuplicates([
        _song(1, 'Blue Sky', artist: 'Nova', durationMs: 200000),
        _song(2, '01 - Blue Sky (1)', artist: 'nova', durationMs: 201500),
        _song(3, 'Blue Sky', artist: 'Nova', durationMs: 260000), // other mix
        _song(4, 'Red Sun', artist: 'Nova'),
      ]);
      expect(groups, hasLength(1));
      expect(groups.single.map((s) => s.id), unorderedEquals([1, 2]));
    });

    test('groups renamed copies with the same size and length', () {
      final groups = findDuplicates([
        _song(1, 'Track A', fileSize: 4000000, durationMs: 180400),
        _song(2, 'Something else', fileSize: 4000000, durationMs: 180100),
        _song(3, 'Track B', fileSize: 3999999, durationMs: 180400),
      ]);
      expect(groups, hasLength(1));
      expect(groups.single.map((s) => s.id), unorderedEquals([1, 2]));
    });

    test('puts the most played copy first', () {
      final groups = findDuplicates([
        _song(1, 'Song', artist: 'X', playCount: 1),
        _song(2, 'Song', artist: 'X', playCount: 9),
      ]);
      expect(groups.single.first.id, 2);
    });

    test('finds nothing in a clean library', () {
      expect(findDuplicates([_song(1, 'A'), _song(2, 'B')]), isEmpty);
    });
  });

  test('pitchLabel rounds to half semitones', () {
    expect(pitchLabel(0), '0');
    expect(pitchLabel(2), '+2');
    expect(pitchLabel(-1.5), '-1.5');
    expect(pitchLabel(0.2), '0');
  });

  test('ringtone helpers', () {
    expect(
      clipTimestamp(const Duration(minutes: 1, seconds: 5, milliseconds: 340)),
      '1:05.3',
    );
    expect(fadeFor(const Duration(seconds: 30)), const Duration(seconds: 2));
    expect(fadeFor(const Duration(seconds: 3)), const Duration(seconds: 1));
  });

  test('historyDayLabel', () {
    final now = DateTime(2026, 12, 15, 10);
    expect(historyDayLabel(DateTime(2026, 12, 15, 1), now), 'Today');
    expect(historyDayLabel(DateTime(2026, 12, 14, 23), now), 'Yesterday');
    expect(historyDayLabel(DateTime(2026, 12, 11), now), 'Friday');
    expect(historyDayLabel(DateTime(2026, 3, 2), now), '2 March');
    expect(historyDayLabel(DateTime(2025, 3, 2), now), '2 March 2025');
  });

  test('hourLabel', () {
    expect(hourLabel(0), '12 AM');
    expect(hourLabel(7), '7 AM');
    expect(hourLabel(12), '12 PM');
    expect(hourLabel(23), '11 PM');
  });

  test('friendlyFolderPath', () {
    expect(friendlyFolderPath('/storage/emulated/0/Music/Pop'), 'Music/Pop');
    expect(friendlyFolderPath('/storage/1A2B-3C4D/Songs'), 'SD card /Songs');
  });

  group('BackupService.parse', () {
    test('accepts a PlaySir backup', () {
      final data = BackupService.parse(
        '{"app":"PlaySir","format":1,"songs":[]}',
      );
      expect(data['format'], 1);
    });

    test('rejects other files', () {
      expect(
        () => BackupService.parse('not json'),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => BackupService.parse('{"app":"Other","format":1}'),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => BackupService.parse('{"app":"PlaySir","format":99}'),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('names files by date', () {
      expect(
        BackupService.fileName(DateTime(2026, 3, 7)),
        'PlaySir-backup-2026-03-07.json',
      );
    });
  });
}
