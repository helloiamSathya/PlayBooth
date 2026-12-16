import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:path_provider/path_provider.dart';

import 'models.dart';
import 'progress.dart';
import 'scanner.dart';

/// Per-show memory: subtitle language, audio track and speed.
class ShowPrefs {
  ShowPrefs({this.subtitle, this.audio, this.speed = 1.0});
  String? subtitle;
  String? audio;
  double speed;

  Map<String, Object?> toJson() => {'s': subtitle, 'a': audio, 'v': speed};
  static ShowPrefs fromJson(Map<String, dynamic> j) =>
      ShowPrefs(subtitle: j['s'] as String?, audio: j['a'] as String?, speed: (j['v'] as num?)?.toDouble() ?? 1.0);
}

/// Where the user is with a title: not started, part way, or watched to the end.
enum WatchState { fresh, watching, finished }

/// Everything the app remembers. Saved as one JSON file in app storage.
class AppStore extends ChangeNotifier {
  late final Directory dataDir;
  File get _file => File('${dataDir.path}${Platform.pathSeparator}state.json');

  List<String> roots = [];
  List<Show> shows = [];
  bool scanning = false;
  bool loaded = false;

  Map<String, Progress> progress = {};
  final Map<String, ShowPrefs> _prefs = {};
  final Map<String, int> _subtitleDelay = {};
  final Map<String, List<int>> _bookmarks = {};
  final Map<String, List<int>> _intros = {};
  final Map<String, String> _frames = {};
  final Set<String> _framesTried = {};

  bool autoNext = true;
  bool nightAudio = false;

  /// 'system', 'light' or 'dark'.
  String themeMode = 'system';
  String deviceName = Platform.isWindows ? 'PlayBooth PC' : 'PlayBooth phone';
  String syncCode = '';
  Map<String, String> peers = {}; // address -> name, remembered for sync.

  Timer? _saveTimer;

  Future<void> load() async {
    dataDir = await getApplicationSupportDirectory();
    try {
      final j = jsonDecode(await _readState()) as Map<String, dynamic>;
      roots = List<String>.from(j['roots'] ?? const []);
      progress = {
        for (final e in (j['progress'] as Map? ?? {}).entries)
          e.key as String: Progress.fromJson(Map<String, dynamic>.from(e.value)),
      };
      (j['prefs'] as Map? ?? {}).forEach(
        (k, v) => _prefs[k as String] = ShowPrefs.fromJson(Map<String, dynamic>.from(v)),
      );
      _subtitleDelay.addAll(Map<String, int>.from(j['subDelay'] ?? const {}));
      (j['bookmarks'] as Map? ?? {}).forEach((k, v) => _bookmarks[k as String] = List<int>.from(v));
      (j['intros'] as Map? ?? {}).forEach((k, v) => _intros[k as String] = List<int>.from(v));
      _frames.addAll(Map<String, String>.from(j['frames'] ?? const {}));
      _framesTried.addAll(List<String>.from(j['framesTried'] ?? const []));
      autoNext = j['autoNext'] ?? true;
      nightAudio = j['nightAudio'] ?? false;
      themeMode = j['themeMode'] ?? 'system';
      deviceName = j['deviceName'] ?? deviceName;
      syncCode = j['syncCode'] ?? '';
      peers = Map<String, String>.from(j['peers'] ?? const {});
    } catch (_) {
      // First run: start empty. A file that exists but cannot be read is set
      // aside first, so the next save can never overwrite the user's library.
      if (await _file.exists()) {
        final stamp = DateTime.now().millisecondsSinceEpoch;
        try {
          await _file.copy('${_file.path}.unreadable-$stamp');
        } catch (_) {}
      }
    }
    if (syncCode.isEmpty) {
      final r = Random.secure();
      syncCode = List.generate(6, (_) => r.nextInt(10)).join();
    }
    loaded = true;
    notifyListeners();
    if (roots.isNotEmpty) await rescan();
  }

  /// Reads state.json, retrying briefly: a save running at the same moment
  /// (it swaps in a new file) can make a single read fail.
  Future<String> _readState() async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await _file.readAsString();
      } on FileSystemException {
        if (attempt >= 5 || !await _file.exists()) rethrow;
        await Future.delayed(const Duration(milliseconds: 200));
      }
    }
  }

  void _changed({bool save = true}) {
    notifyListeners();
    if (!save) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), saveNow);
  }

  Future<void> saveNow() async {
    _saveTimer?.cancel();
    final data = jsonEncode({
      'roots': roots,
      'progress': {for (final e in progress.entries) e.key: e.value.toJson()},
      'prefs': {for (final e in _prefs.entries) e.key: e.value.toJson()},
      'subDelay': _subtitleDelay,
      'bookmarks': _bookmarks,
      'intros': _intros,
      'frames': _frames,
      'framesTried': _framesTried.toList(),
      'autoNext': autoNext,
      'nightAudio': nightAudio,
      'themeMode': themeMode,
      'deviceName': deviceName,
      'syncCode': syncCode,
      'peers': peers,
    });
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(data, flush: true);
    await tmp.rename(_file.path);
  }

  // Library ------------------------------------------------------------------

  Future<void> addRoot(String path) async {
    if (roots.contains(path)) return;
    roots = [...roots, path];
    _changed();
    await rescan();
  }

  Future<void> removeRoot(String path) async {
    roots = roots.where((r) => r != path).toList();
    _changed();
    await rescan();
  }

  Future<void> rescan() async {
    scanning = true;
    notifyListeners();
    try {
      shows = await scanLibrary(roots);
    } finally {
      scanning = false;
      notifyListeners();
    }
  }

  List<Show> byCategory(Category c) => shows.where((s) => s.category == c).toList();

  Show? showOf(Episode e) {
    for (final s in shows) {
      if (s.episodes.contains(e)) return s;
    }
    return null;
  }

  // Progress -----------------------------------------------------------------

  Progress? progressOf(Episode e) => progress[e.key];

  void saveProgress(Episode e, Duration position, Duration duration) {
    if (duration <= Duration.zero) return;
    final watched = position.inMilliseconds >= duration.inMilliseconds * watchedFraction;
    progress[e.key] = Progress(
      position: watched ? Duration.zero : position,
      duration: duration,
      updated: DateTime.now().millisecondsSinceEpoch,
      watched: watched || (progress[e.key]?.watched ?? false) && position.inSeconds < 5,
    );
    _changed();
  }

  void setWatched(Episode e, bool watched) {
    final old = progress[e.key];
    progress[e.key] = Progress(
      position: Duration.zero,
      duration: old?.duration ?? Duration.zero,
      updated: DateTime.now().millisecondsSinceEpoch,
      watched: watched,
    );
    _changed();
  }

  void mergeProgress(Map<String, Progress> theirs) {
    progress = merge(progress, theirs);
    _changed();
  }

  /// The episode to play when the user presses Resume on a show.
  Episode resumeEpisode(Show show) {
    Episode? latest;
    var latestTime = -1;
    for (final e in show.episodes) {
      final p = progress[e.key];
      if (p != null && p.updated > latestTime) {
        latest = e;
        latestTime = p.updated;
      }
    }
    if (latest == null) return show.episodes.first;
    if (progress[latest.key]!.watched) {
      return nextEpisode(show, latest) ?? latest;
    }
    return latest;
  }

  WatchState watchStateOf(Show show) {
    if (!show.episodes.any((e) => progress[e.key]?.watched == true || progress[e.key]?.inProgress == true)) {
      return WatchState.fresh;
    }
    final e = resumeEpisode(show);
    return progress[e.key]?.watched == true && nextEpisode(show, e) == null ? WatchState.finished : WatchState.watching;
  }

  /// The episode the main button plays: a finished title starts over.
  Episode playTarget(Show show) =>
      watchStateOf(show) == WatchState.finished ? show.episodes.first : resumeEpisode(show);

  Episode? nextEpisode(Show show, Episode e) {
    final i = show.episodes.indexOf(e);
    return i >= 0 && i + 1 < show.episodes.length ? show.episodes[i + 1] : null;
  }

  /// Shows touched most recently, each with the episode to continue.
  List<(Show, Episode)> continueWatching() {
    final out = <(Show, Episode, int)>[];
    for (final s in shows) {
      var touched = 0;
      for (final e in s.episodes) {
        touched = max(touched, progress[e.key]?.updated ?? 0);
      }
      if (touched == 0) continue;
      final e = resumeEpisode(s);
      final p = progress[e.key];
      final finished = p?.watched == true && nextEpisode(s, e) == null;
      if (!finished) out.add((s, e, touched));
    }
    out.sort((a, b) => b.$3.compareTo(a.$3));
    return [for (final x in out) (x.$1, x.$2)];
  }

  // Per-show and per-file memory --------------------------------------------

  ShowPrefs prefsOf(Show s) => _prefs.putIfAbsent(s.id, ShowPrefs.new);
  void savePrefs() => _changed();

  Duration subtitleDelayOf(Episode e) => Duration(milliseconds: _subtitleDelay[e.key] ?? 0);
  void setSubtitleDelay(Episode e, Duration d) {
    _subtitleDelay[e.key] = d.inMilliseconds;
    _changed();
  }

  List<Duration> bookmarksOf(Episode e) => [
    for (final ms in _bookmarks[e.key] ?? const <int>[]) Duration(milliseconds: ms),
  ];
  void addBookmark(Episode e, Duration at) {
    (_bookmarks[e.key] ??= []).add(at.inMilliseconds);
    _bookmarks[e.key]!.sort();
    _changed();
  }

  void removeBookmark(Episode e, Duration at) {
    _bookmarks[e.key]?.remove(at.inMilliseconds);
    _changed();
  }

  String _introKey(Show s, Episode e) => '${s.id}|${e.season}';
  (Duration, Duration)? introOf(Show s, Episode e) {
    final v = _intros[_introKey(s, e)];
    return v == null ? null : (Duration(milliseconds: v[0]), Duration(milliseconds: v[1]));
  }

  void setIntro(Show s, Episode e, Duration start, Duration end) {
    _intros[_introKey(s, e)] = [start.inMilliseconds, end.inMilliseconds];
    _changed();
  }

  void clearIntro(Show s, Episode e) {
    _intros.remove(_introKey(s, e));
    _changed();
  }

  /// A frame taken from the video, used as a cover when there is no poster.
  String? frameOf(Show s) {
    final f = _frames[s.id];
    return f != null && File(f).existsSync() ? f : null;
  }

  /// True for a title with no picture of any kind that has not been tried yet.
  bool wantsFrame(Show s) => s.poster == null && !_framesTried.contains(s.id) && frameOf(s) == null;

  Future<void> markFrameTried(Show s) async {
    _framesTried.add(s.id);
    await saveNow();
  }

  Future<void> saveFrame(Show s, Uint8List png) async {
    final dir = Directory('${dataDir.path}${Platform.pathSeparator}frames');
    await dir.create(recursive: true);
    final name = s.id.hashCode.toUnsigned(32).toRadixString(16);
    final file = File('${dir.path}${Platform.pathSeparator}$name.png');
    await file.writeAsBytes(png);
    _frames[s.id] = file.path;
    _changed();
  }

  // Settings -----------------------------------------------------------------

  void update(void Function() change) {
    change();
    _changed();
  }
}
