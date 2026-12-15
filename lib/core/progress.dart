/// Watch progress and the rule for merging it between devices.
library;

const watchedFraction = 0.9;

class Progress {
  const Progress({required this.position, required this.duration, required this.updated, this.watched = false});

  final Duration position;
  final Duration duration;

  /// Milliseconds since the epoch, on the device that wrote it.
  final int updated;
  final bool watched;

  double get fraction =>
      duration.inMilliseconds == 0 ? 0 : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);

  bool get inProgress => !watched && position.inSeconds > 5;

  Map<String, Object> toJson() => {
    'p': position.inMilliseconds,
    'd': duration.inMilliseconds,
    'u': updated,
    'w': watched,
  };

  static Progress fromJson(Map<String, dynamic> j) => Progress(
    position: Duration(milliseconds: (j['p'] as num).toInt()),
    duration: Duration(milliseconds: (j['d'] as num).toInt()),
    updated: (j['u'] as num).toInt(),
    watched: j['w'] == true,
  );
}

/// Newest entry wins, per episode.
Map<String, Progress> merge(Map<String, Progress> mine, Map<String, Progress> theirs) {
  final out = {...mine};
  theirs.forEach((key, value) {
    final current = out[key];
    if (current == null || value.updated > current.updated) out[key] = value;
  });
  return out;
}
