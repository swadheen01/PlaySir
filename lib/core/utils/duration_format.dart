/// Formatting helpers for track times and listening totals.
extension PlaySirDurationFormat on Duration {
  /// Track timestamp: `3:07`, `12:45`, `1:02:09`.
  String toTimestamp() {
    final d = isNegative ? Duration.zero : this;
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60);
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
    }
    return '$minutes:$seconds';
  }

  /// Listening total: `0m`, `45m`, `3h 12m`, `1,204h 5m`.
  String toListeningTotal() {
    final d = isNegative ? Duration.zero : this;
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60);
    if (hours == 0) return '${minutes}m';
    return '${_groupThousands(hours)}h ${minutes}m';
  }

  /// Countdown for the sleep timer: `14:59`, `1:00:00`.
  String toCountdown() => toTimestamp();
}

String _groupThousands(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}
