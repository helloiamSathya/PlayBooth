import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vlc_player/vlc_player.dart';
import 'package:window_manager/legacy.dart';

import '../core/frames.dart';
import '../core/models.dart';
import '../core/srt.dart';
import '../main.dart';
import 'show_page.dart';
import 'player_system.dart';
import 'screen_awake.dart';
import 'theme.dart';
import 'widgets.dart';

void playEpisode(BuildContext context, Show show, Episode episode, {bool replace = false}) {
  final route = PageRouteBuilder<void>(
    pageBuilder: (_, _, _) => PlayerPage(show: show, episode: episode),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  );
  replace ? Navigator.of(context).pushReplacement(route) : Navigator.of(context).push(route);
}

/// Set PLAYBOOTH_TRACE to log player state, for testing.
final _trace = Platform.environment.containsKey('PLAYBOOTH_TRACE');

/// Whether the player fills the whole screen. Kept across episodes.
bool _fullscreen = false;

/// Whether the portrait phone player was pulled down to fill the upright screen. Kept across episodes.
bool _tall = false;

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.show, required this.episode});
  final Show show;
  final Episode episode;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final VlcPlayerController _c;
  late final Duration _resumeAt;
  final _focus = FocusNode();

  // Keeps one VlcPlayer alive when the layout switches between portrait and full screen:
  // a rebuilt one would attach the same controller twice.
  final _videoKey = GlobalKey();

  Show get show => widget.show;
  Episode get ep => widget.episode;

  void update(VoidCallback change) => setState(change);

  bool _controls = true;
  bool _locked = false;
  bool _setupDone = false;
  bool _ended = false;
  bool _nextCancelled = false;
  bool _stopAtEnd = false;
  bool _frameTaken = false;
  Timer? _hideTimer;
  Timer? _saveTimer;
  Timer? _sleepTimer;
  DateTime? _sleepAt;

  List<String> _recap = const [];
  String? _subtitleChoice;
  List<Cue> _cues = const [];
  String? _flash; // Short label after a gesture: "+10 s", "Volume 120".
  Timer? _flashTimer;
  double _dim = 0; // 0 = normal, up to 0.8 = darkest.
  int _volume = 100;
  double? _speedBeforeHold;
  Duration? _introStartMark;
  bool _pip = false; // Shrunk to a small window over the home screen.
  bool? _sentPlaying;
  double _pull = _tall ? 1 : 0; // 0 = small player over the episode list, 1 = fills the upright screen.
  bool _pulling = false;

  @override
  void initState() {
    super.initState();
    final p = store.progressOf(ep);
    final saved = p != null && p.inProgress ? p.position : Duration.zero;
    // Rewind 5 s on resume so the scene makes sense again.
    _resumeAt = saved > const Duration(seconds: 10) ? saved - const Duration(seconds: 5) : Duration.zero;
    _c = VlcPlayerController(
      mediaSource: VlcMediaSource(uri: Uri.file(ep.path), startPosition: _resumeAt),
      autoPlay: true,
      options: [if (store.nightAudio) '--audio-filter=compressor', if (store.nightAudio) '--compressor-ratio=6'],
    );
    FrameGrabber.playersOpen.value++;
    _c.addListener(_onValue);
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _save();
      _syncSystem();
      ScreenAwake.renew(this);
    });
    PlayerSystem.attach(this, onCommand: _onSystemCommand, onPip: _onPip);
    ScreenAwake.hold(this);
    _applyFullscreen();
    _scheduleHide();
  }

  @override
  void dispose() {
    final last = _c.value;
    final keep = _setupDone && last.duration > Duration.zero;
    // Saved just after the teardown: it redraws the pages behind, which are locked until then.
    scheduleMicrotask(() {
      if (keep) store.saveProgress(ep, _ended ? last.duration : last.position, last.duration);
      store.saveNow();
      FrameGrabber.playersOpen.value--;
    });
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    _sleepTimer?.cancel();
    _flashTimer?.cancel();
    _c.removeListener(_onValue);
    PlayerSystem.detach(this);
    _c.dispose();
    _focus.dispose();
    ScreenAwake.release(this);
    super.dispose();
  }

  void _save() {
    final v = _c.value;
    if (_setupDone && v.duration > Duration.zero) {
      store.saveProgress(ep, _ended ? v.duration : v.position, v.duration);
    }
  }

  // Engine events -------------------------------------------------------------

  void _onValue() {
    final v = _c.value;
    if (_trace)
      debugPrint(
        '[player] ${v.state} ready=${v.isReady} pos=${v.position} dur=${v.duration} err=${v.errorDescription}',
      );
    if (!_setupDone && v.isReady && v.duration > Duration.zero) {
      _setupDone = true;
      unawaited(_setup());
      _scheduleHide();
    }
    if (v.state == VlcPlaybackState.ended && !_ended) {
      _ended = true;
      _save();
      if (_stopAtEnd) {
        Navigator.of(context).maybePop();
      } else if (store.autoNext && !_nextCancelled && _next != null) {
        _goNext();
      } else {
        setState(() => _controls = true);
      }
    }
    if (!_frameTaken && v.position > const Duration(minutes: 1) && show.poster == null && store.frameOf(show) == null) {
      _frameTaken = true;
      _c.takeSnapshot(width: 640).then((png) => store.saveFrame(show, png)).catchError((_) {});
    }
    if (v.isPlaying != _sentPlaying) _syncSystem();
    if (mounted) setState(() {});
  }

  // Lock screen and picture-in-picture (Android) -------------------------------

  /// Tells the lock-screen controls what is playing, and allows picture-in-picture while it plays.
  void _syncSystem() {
    final v = _c.value;
    if (!_setupDone) return;
    if (v.isPlaying != _sentPlaying) {
      final size = v.videoSize;
      PlayerSystem.setPip(
        this,
        enabled: v.isPlaying,
        width: size == null || size.width <= 0 ? 16 : size.width.round(),
        height: size == null || size.height <= 0 ? 9 : size.height.round(),
      );
    }
    _sentPlaying = v.isPlaying;
    PlayerSystem.update(
      this,
      title: show.title,
      subtitle: _subline(show, ep),
      poster: show.poster ?? store.frameOf(show),
      playing: v.isPlaying,
      position: v.position,
      duration: v.duration,
      speed: v.playbackSpeed,
    );
  }

  void _onSystemCommand(String command, int? arg) {
    switch (command) {
      case 'play':
        if (!_c.value.isPlaying) _togglePlay();
      case 'pause':
        if (_c.value.isPlaying) _togglePlay();
      case 'back':
        _seekBy(-10);
      case 'forward':
        _seekBy(10);
      case 'seek' when arg != null:
        _c.seekTo(Duration(milliseconds: arg)).then((_) => _syncSystem());
    }
  }

  void _onPip(bool on, bool closed) {
    if (!mounted) return;
    if (on) {
      // Only the picture fits in the small window: close any open sheet.
      Navigator.of(context).popUntil((route) => route is! PopupRoute);
    }
    setState(() {
      _pip = on;
      if (on) _controls = false;
    });
    if (closed) {
      // Closing the small window stops the video, like leaving the player.
      _c.pause();
      _save();
      store.saveNow();
    }
  }

  /// Per-show memory: subtitles, audio track, speed; per-file subtitle delay.
  Future<void> _setup() async {
    final prefs = store.prefsOf(show);
    try {
      // The show's remembered choice, if this file has it; otherwise its first subtitle file.
      final chosen = await _chooseSubtitle(prefs.subtitle, remember: false);
      if (!chosen && ep.subtitles.isNotEmpty) await _chooseSubtitle(ep.subtitles.first.language, remember: false);
      if (prefs.audio != null) {
        final tracks = await _c.getAudioTracks();
        final match = tracks.where((t) => t.name == prefs.audio).firstOrNull;
        if (match != null) await _c.setAudioTrack(match.id);
      }
      if (prefs.speed != 1.0) await _c.setPlaybackSpeed(prefs.speed);
      final delay = store.subtitleDelayOf(ep);
      if (delay != Duration.zero) await _c.setSubtitleDelay(delay);
    } on VlcPlayerException {
      // A missing track is not worth stopping playback for.
    }
    if (_resumeAt > Duration.zero && _cues.isNotEmpty) {
      setState(() => _recap = recap(_cues, _resumeAt + const Duration(seconds: 5)));
      Timer(const Duration(seconds: 12), () {
        if (mounted) setState(() => _recap = const []);
      });
    }
  }

  /// [choice] is an external subtitle language, an embedded track name, or 'Off'.
  /// Returns false, changing nothing, when this file has no such subtitle.
  Future<bool> _chooseSubtitle(String? choice, {bool remember = true}) async {
    if (choice == null) return false;
    if (choice == 'Off') {
      await _c.disableSubtitle();
      _cues = const [];
    } else {
      // "Japanese" from one file and "Japanese - [Japanese]" from another are the same choice.
      bool same(String name) => name == choice || trackLabel(name) == trackLabel(choice);
      final external = ep.subtitles.where((s) => same(s.language)).firstOrNull;
      if (external != null) {
        await _c.addSubtitle(Uri.file(external.path));
        _loadCues(external.path);
      } else {
        final tracks = await _c.getSubtitleTracks();
        final match = tracks.where((t) => t.id >= 0 && same(t.name)).firstOrNull;
        if (match == null) return false;
        await _c.setSubtitleTrack(match.id);
        _cues = const [];
      }
    }
    _subtitleChoice = choice;
    if (remember) {
      store.prefsOf(show).subtitle = choice;
      store.savePrefs();
    }
    return true;
  }

  void _loadCues(String path) {
    try {
      final f = File(path);
      if (f.lengthSync() < 5 * 1024 * 1024) {
        _cues = parseSrt(f.readAsStringSync());
      }
    } catch (_) {
      _cues = const [];
    }
  }

  Episode? get _next => store.nextEpisode(show, ep);

  void _goNext() {
    final next = _next;
    if (next == null) return;
    // Moving on in the last tenth counts as watched; earlier, the place is kept to come back to.
    final v = _c.value;
    if (v.duration > Duration.zero && v.position >= v.duration * 0.9) _ended = true;
    _save();
    playEpisode(context, show, next, replace: true);
  }

  // Controls ------------------------------------------------------------------

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _c.value.isPlaying) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _scheduleHide();
  }

  void _showFlash(String text) {
    _flashTimer?.cancel();
    setState(() => _flash = text);
    _flashTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  Future<void> _togglePlay() async {
    final v = _c.value;
    if (v.state == VlcPlaybackState.ended) {
      // A finished file ignores play: start it again, from where the bar was put if it was moved.
      final from = v.position < v.duration - const Duration(seconds: 2) ? v.position : Duration.zero;
      _ended = false;
      await _c.stop();
      await _c.play();
      if (from > Duration.zero) await _c.seekTo(from);
    } else {
      v.isPlaying ? await _c.pause() : await _c.play();
    }
    setState(() => _controls = true);
    _scheduleHide();
  }

  Future<void> _seekBy(int seconds) async {
    final v = _c.value;
    final target = Duration(
      milliseconds: (v.position.inMilliseconds + seconds * 1000).clamp(0, max(0, v.duration.inMilliseconds - 1000)),
    );
    await _c.seekTo(target);
    _showFlash(seconds > 0 ? '+$seconds s' : '$seconds s');
    _syncSystem();
  }

  Future<void> _setVolume(int v) async {
    _volume = v.clamp(0, 200);
    await _c.setVolume(_volume);
    _showFlash('Volume $_volume%');
  }

  Future<void> _applyFullscreen() async {
    if (Platform.isWindows) {
      await windowManager.setFullScreen(_fullscreen);
    } else if (Platform.isAndroid || Platform.isIOS) {
      if (_fullscreen) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else {
        await SystemChrome.setEnabledSystemUIMode(_tall ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
        // Turn back to portrait first: with every orientation allowed at once,
        // a phone lying flat would stay sideways.
        await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
        await Future<void>.delayed(const Duration(seconds: 1));
        if (!_fullscreen) await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      }
    }
  }

  Future<void> _toggleFullscreen() async {
    setState(() => _fullscreen = !_fullscreen);
    await _applyFullscreen();
  }

  // Pulling the portrait player down fills the upright screen; pushing it up brings the episode list back.

  void _pullBy(double fraction) => setState(() {
    _pulling = true;
    _pull = (_pull + fraction).clamp(0.0, 1.0);
  });

  void _pullEnd(double velocity) {
    // A flick decides by its direction; a slow drag has to cover a fifth of the way.
    _setTall(velocity.abs() > 300 ? velocity > 0 : (_tall ? _pull > 0.8 : _pull > 0.2));
  }

  void _setTall(bool tall) {
    final changed = tall != _tall;
    setState(() {
      _pulling = false;
      _tall = tall;
      _pull = tall ? 1 : 0;
    });
    if (changed && (Platform.isAndroid || Platform.isIOS)) {
      SystemChrome.setEnabledSystemUIMode(tall ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    }
  }

  Future<bool> _leave() async {
    if (_fullscreen && !Platform.isWindows) {
      // Back from a full-screen phone player returns to the portrait view.
      await _toggleFullscreen();
      return false;
    }
    if (_tall) {
      _setTall(false);
      return false;
    }
    if (_fullscreen) {
      _fullscreen = false;
      await _applyFullscreen();
    }
    return true;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.keyK) {
      _togglePlay();
    } else if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.keyL) {
      _seekBy(10);
    } else if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.keyJ) {
      _seekBy(-10);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _setVolume(_volume + 10);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _setVolume(_volume - 10);
    } else if (k == LogicalKeyboardKey.keyF) {
      _toggleFullscreen();
    } else if (k == LogicalKeyboardKey.keyN) {
      _goNext();
    } else if (k == LogicalKeyboardKey.keyM) {
      _setVolume(_volume == 0 ? 100 : 0);
    } else if (k == LogicalKeyboardKey.keyS) {
      _subtitleSheet();
    } else if (k == LogicalKeyboardKey.keyB) {
      _bookmark();
    } else if (k == LogicalKeyboardKey.escape) {
      if (_fullscreen) {
        _toggleFullscreen();
      } else {
        Navigator.of(context).maybePop();
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // Sheets --------------------------------------------------------------------

  Future<T?> _sheet<T>(String title, List<Widget> Function(StateSetter) children) {
    // Sheets open from the page's own context, above the player's dark theme: give them that theme too.
    final dark = buildTheme(Brightness.dark);
    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: dark.extension<Palette>()!.surface,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => Theme(
        data: dark,
        child: DefaultTextStyle.merge(
          style: dark.textTheme.bodyMedium,
          child: StatefulBuilder(
            builder: (context, setSheet) => SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(Space.xl, Space.lg, Space.xl, Space.xl),
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: Space.sm),
                    ...children(setSheet),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _option(String label, bool selected, VoidCallback onTap) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    trailing: selected
        ? Builder(builder: (context) => SoftIcon(iconCheck, filled: true, color: context.c.accentText))
        : null,
    onTap: onTap,
  );

  Future<void> _subtitleSheet() async {
    List<VlcTrackDescription> embedded = const [];
    try {
      embedded = await _c.getSubtitleTracks();
    } on VlcPlayerException {
      // Shown without embedded tracks.
    }
    final externalNames = {for (final s in ep.subtitles) s.language};
    if (!mounted) return;
    await _sheet<void>('Subtitles', (setSheet) {
      final delay = store.subtitleDelayOf(ep);
      Future<void> shift(int ms) async {
        final d = delay + Duration(milliseconds: ms);
        store.setSubtitleDelay(ep, d);
        await _c.setSubtitleDelay(d);
        setSheet(() {});
      }

      void pick(String choice) {
        _chooseSubtitle(choice);
        Navigator.pop(context);
      }

      return [
        _option('Off', _subtitleChoice == 'Off', () => pick('Off')),
        for (final s in ep.subtitles)
          _option('${s.language} (file)', _subtitleChoice == s.language, () => pick(s.language)),
        for (final t in embedded)
          if (!externalNames.contains(t.name) && t.id >= 0)
            _option(trackLabel(t.name), _subtitleChoice == t.name, () => pick(t.name)),
        const Divider(height: Space.xl),
        Builder(builder: (context) => Text('Timing for this file', style: Theme.of(context).textTheme.bodySmall)),
        Row(
          children: [
            RoundButton(iconRemove, 'Show subtitles earlier', () => shift(-100)),
            Expanded(
              child: Text(
                delay == Duration.zero
                    ? 'In sync'
                    : '${delay.inMilliseconds > 0 ? '+' : ''}${(delay.inMilliseconds / 1000).toStringAsFixed(1)} s',
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            RoundButton(iconAdd, 'Show subtitles later', () => shift(100)),
          ],
        ),
      ];
    });
  }

  Future<void> _audioSheet() async {
    List<VlcTrackDescription> tracks = const [];
    try {
      tracks = await _c.getAudioTracks();
    } on VlcPlayerException {
      // Shown empty.
    }
    if (!mounted) return;
    final current = store.prefsOf(show).audio;
    await _sheet<void>(
      'Audio',
      (_) => [
        if (tracks.isEmpty) const Text('This video has one audio track.'),
        for (final t in tracks.where((t) => t.id >= 0))
          _option(
            t.language == null || t.name.contains(t.language!)
                ? trackLabel(t.name)
                : '${trackLabel(t.name)} · ${t.language}',
            current == t.name,
            () {
              _c.setAudioTrack(t.id);
              store.prefsOf(show).audio = t.name;
              store.savePrefs();
              Navigator.pop(context);
            },
          ),
      ],
    );
  }

  Future<void> _speedSheet() async {
    final current = _c.value.playbackSpeed;
    await _sheet<void>(
      'Playback speed',
      (_) => [
        for (final s in const [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
          _option(s == 1.0 ? 'Normal' : '$s×', (current - s).abs() < 0.01, () {
            _c.setPlaybackSpeed(s);
            store.prefsOf(show).speed = s;
            store.savePrefs();
            Navigator.pop(context);
          }),
      ],
    );
  }

  void _bookmark() {
    store.addBookmark(ep, _c.value.position);
    _showFlash('Bookmarked ${formatTime(_c.value.position)}');
  }

  Future<void> _moreSheet() async {
    final intro = store.introOf(show, ep);
    final isSeries = show.category == Category.series || show.category == Category.anime;
    await _sheet<void>(
      'More',
      (setSheet) => [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const SoftIcon(iconBookmark),
          title: const Text('Bookmark this moment'),
          onTap: () {
            Navigator.pop(context);
            _bookmark();
          },
        ),
        for (final b in store.bookmarksOf(ep))
          ListTile(
            contentPadding: const EdgeInsets.only(left: Space.xxl + Space.sm),
            title: Text('Jump to ${formatTime(b)}'),
            onTap: () {
              Navigator.pop(context);
              _c.seekTo(b);
            },
            trailing: RoundButton(iconDelete, 'Delete bookmark', () {
              store.removeBookmark(ep, b);
              setSheet(() {});
            }),
          ),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const SoftIcon(iconSpeed),
          title: const Text('Playback speed'),
          trailing: Text('${_c.value.playbackSpeed}×'),
          onTap: () {
            Navigator.pop(context);
            _speedSheet();
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const SoftIcon(iconTimer),
          title: Text(
            _sleepAt == null && !_stopAtEnd
                ? 'Sleep timer'
                : _stopAtEnd
                ? 'Sleep timer: end of this video'
                : 'Sleep timer: ${_sleepAt!.difference(DateTime.now()).inMinutes + 1} min left',
          ),
          onTap: () {
            Navigator.pop(context);
            _sleepSheet();
          },
        ),
        if (isSeries) ...[
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const SoftIcon(iconSkip),
            title: Text(_introStartMark == null ? 'Mark intro start here' : 'Mark intro end here'),
            subtitle: Text(
              intro == null
                  ? 'Then every episode of this season gets a Skip intro button'
                  : 'Intro set: ${formatTime(intro.$1)} – ${formatTime(intro.$2)}',
            ),
            onTap: () {
              final pos = _c.value.position;
              if (_introStartMark == null) {
                _introStartMark = pos;
                _showFlash('Intro start marked');
              } else if (pos > _introStartMark!) {
                store.setIntro(show, ep, _introStartMark!, pos);
                _introStartMark = null;
                _showFlash('Intro saved for this season');
              }
              Navigator.pop(context);
            },
          ),
          if (intro != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const SoftIcon(iconDelete),
              title: const Text('Remove intro marks'),
              onTap: () {
                store.clearIntro(show, ep);
                Navigator.pop(context);
              },
            ),
        ],
      ],
    );
  }

  Future<void> _sleepSheet() async {
    void set(Duration? d, {bool atEnd = false}) {
      _sleepTimer?.cancel();
      _sleepAt = null;
      _stopAtEnd = atEnd;
      if (d != null) {
        _sleepAt = DateTime.now().add(d);
        _sleepTimer = Timer(d, () {
          _c.pause();
          _save();
          if (mounted) setState(() => _sleepAt = null);
        });
      }
      Navigator.pop(context);
      setState(() {});
    }

    await _sheet<void>(
      'Sleep timer',
      (_) => [
        _option('Off', _sleepAt == null && !_stopAtEnd, () => set(null)),
        for (final m in const [15, 30, 45, 60]) _option('$m minutes', false, () => set(Duration(minutes: m))),
        _option('End of this video', _stopAtEnd, () => set(null, atEnd: true)),
      ],
    );
  }

  // Layout --------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final portraitPhone = !_pip && !_fullscreen && size.width < 600 && size.height > size.width;
    final video = _VideoArea(key: _videoKey, state: this, compact: portraitPhone);
    final body = portraitPhone
        ? TweenAnimationBuilder<double>(
            tween: Tween(end: _pull),
            duration: _pulling ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, t, _) {
              final inset = MediaQuery.viewPaddingOf(context).top * (1 - t);
              final small = size.width * 9 / 16;
              final height = small + (size.height - small) * t;
              return Stack(
                children: [
                  if (t < 1)
                    Positioned(
                      top: inset + height,
                      left: 0,
                      right: 0,
                      height: size.height - MediaQuery.viewPaddingOf(context).top - small,
                      child: _Details(state: this),
                    ),
                  Positioned(top: inset, left: 0, right: 0, height: height, child: video),
                ],
              );
            },
          )
        : video;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _leave() && context.mounted) Navigator.of(context).pop();
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        // The player is dark in both themes: a bright frame around video tires the eyes.
        child: Theme(
          data: buildTheme(Brightness.dark),
          child: Scaffold(backgroundColor: Colors.black, body: body),
        ),
      ),
    );
  }
}

/// The picture plus every overlay: gestures, controls, recap, skip and next.
class _VideoArea extends StatelessWidget {
  const _VideoArea({super.key, required this.state, required this.compact});
  final _PlayerPageState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final v = s._c.value;
    final intro = store.introOf(s.show, s.ep);
    final remaining = v.duration - v.position;
    final next = s._next;
    final showNext =
        store.autoNext &&
        next != null &&
        !s._nextCancelled &&
        v.duration > const Duration(minutes: 2) &&
        remaining <= const Duration(seconds: 10) &&
        remaining > Duration.zero;
    final inIntro = intro != null && v.position >= intro.$1 && v.position < intro.$2 - const Duration(seconds: 2);

    return LayoutBuilder(
      builder: (context, box) {
        // Desktop: moving the mouse shows the controls; the pointer hides with them.
        return MouseRegion(
          cursor: s._controls || s._locked ? SystemMouseCursors.basic : SystemMouseCursors.none,
          onHover: (_) {
            if (s._locked) return;
            if (!s._controls) s.update(() => s._controls = true);
            s._scheduleHide();
          },
          // Drags are caught around everything, so one that starts on a button still counts.
          // In full screen the right half sets the volume and the left half the brightness;
          // in portrait, dragging down fills the screen.
          child: GestureDetector(
            onVerticalDragEnd: s._locked || !compact ? null : (d) => s._pullEnd(d.primaryVelocity ?? 0),
            onVerticalDragCancel: s._locked || !compact ? null : () => s._pulling ? s._pullEnd(0) : null,
            onVerticalDragUpdate: s._locked
                ? null
                : (d) {
                    if (compact) {
                      final screen = MediaQuery.sizeOf(context);
                      s._pullBy(d.delta.dy / (screen.height - screen.width * 9 / 16));
                      return;
                    }
                    final step = -d.delta.dy / box.maxHeight;
                    if (d.localPosition.dx > box.maxWidth / 2) {
                      s._volume = (s._volume + step * 200).round().clamp(0, 200);
                      s._c.setVolume(s._volume);
                      s._showFlash('Volume ${s._volume}%');
                    } else {
                      s.update(() => s._dim = (s._dim - step).clamp(0.0, 0.8));
                      s._showFlash('Brightness ${((1 - s._dim / 0.8) * 100).round()}%');
                    }
                  },
            child: Stack(
              fit: StackFit.expand,
              children: [
                VlcPlayer(controller: s._c),
                // In picture-in-picture the window is too small for anything but the picture.
                if (!s._pip) ...[
                  IgnorePointer(
                    child: ColoredBox(color: Colors.black.withValues(alpha: s._dim)),
                  ),
                  // Gestures: tap toggles controls, double-tap a side seeks,
                  // hold for 2× speed.
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: s._locked ? () => s.update(() => s._controls = !s._controls) : s._toggleControls,
                    onDoubleTapDown: s._locked
                        ? null
                        : (d) => s._seekBy(d.localPosition.dx < box.maxWidth / 2 ? -5 : 5),
                    onDoubleTap: s._locked ? null : () {},
                    onLongPressStart: s._locked
                        ? null
                        : (_) {
                            s._speedBeforeHold = v.playbackSpeed;
                            s._c.setPlaybackSpeed(2);
                            s._showFlash('2× speed');
                          },
                    onLongPressEnd: s._locked
                        ? null
                        : (_) {
                            s._c.setPlaybackSpeed(s._speedBeforeHold ?? 1);
                            s._speedBeforeHold = null;
                          },
                  ),
                  if (s._flash != null)
                    Center(
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
                          decoration: BoxDecoration(
                            color: AppColors.scrim,
                            borderRadius: BorderRadius.circular(Radii.pill),
                          ),
                          child: Text(s._flash!, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                        ),
                      ),
                    ),
                  if (!v.isReady && !v.hasError) const Center(child: CircularProgressIndicator()),
                  if (v.hasError)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(Space.xl),
                        child: Text(
                          'This file could not be played.\n${v.errorDescription ?? ''}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  // The recap steps aside while the controls are up, so the two never overlap.
                  if (s._recap.isNotEmpty && !s._controls)
                    _RecapCard(lines: s._recap, onClose: () => s.update(() => s._recap = const [])),
                  AnimatedOpacity(
                    opacity: s._controls ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: IgnorePointer(
                      ignoring: !s._controls,
                      child: s._locked ? _LockedOverlay(state: s) : _Controls(state: s, compact: compact),
                    ),
                  ),
                  if (inIntro && !s._locked)
                    Positioned(
                      right: Space.xl,
                      bottom: compact && !_tall ? 56 : 120,
                      child: FilledButton.icon(
                        onPressed: () => s._c.seekTo(intro.$2),
                        icon: SoftIcon(iconSkip, filled: true, color: context.c.onAccent),
                        label: const Text('Skip intro'),
                      ),
                    ),
                  if (showNext && !s._locked)
                    Positioned(
                      right: Space.xl,
                      bottom: compact && !_tall ? 56 : 120,
                      child: _NextCard(
                        label: episodeLabel(s.show, next),
                        title: next.title,
                        seconds: max(1, remaining.inSeconds),
                        onPlay: s._goNext,
                        onCancel: () => s.update(() => s._nextCancelled = true),
                      ),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.state, required this.compact});
  final _PlayerPageState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final v = s._c.value;
    final ms = v.duration.inMilliseconds;
    Widget action(IconData icon, String label, VoidCallback onTap) => TextButton.icon(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: Space.md),
      ),
      icon: SoftIcon(icon, size: 22, color: Colors.white),
      label: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        // The shading must not take taps: they belong to the gestures underneath, which hide the controls.
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.25, 0.65, 1],
                colors: [Color(0xB3000000), Color(0x00000000), Color(0x00000000), Color(0xCC000000)],
              ),
            ),
          ),
        ),
        SafeArea(
          // The small portrait player already sits below the status bar.
          top: !compact || _tall,
          bottom: !compact || _tall,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? Space.sm : Space.xl,
              vertical: compact ? Space.xs : Space.lg,
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    RoundButton(iconBack, 'Back', () => Navigator.of(context).maybePop()),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: IgnorePointer(
                        child: Column(
                          children: [
                            Text(
                              compact ? s.show.title : s.ep.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                            if (!compact)
                              Text(
                                _subline(s.show, s.ep),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: Color(0xFFD5DAE4)),
                              ),
                          ],
                        ),
                      ),
                    ),
                    RoundButton(
                      iconLock,
                      'Lock screen',
                      () => s.update(() {
                        s._locked = true;
                        s._controls = true;
                        s._scheduleHide();
                      }),
                    ),
                    RoundButton(iconMore, 'More', s._moreSheet),
                  ],
                ),
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    RoundButton(iconReplay, 'Back 10 seconds', () => s._seekBy(-10), size: compact && !_tall ? 48 : 72),
                    SizedBox(width: compact ? Space.xl : 72),
                    RoundButton(
                      v.isPlaying ? iconPause : iconPlay,
                      v.isPlaying ? 'Pause' : 'Play',
                      s._togglePlay,
                      size: compact && !_tall ? 56 : 96,
                      filled: true,
                    ),
                    SizedBox(width: compact ? Space.xl : 72),
                    RoundButton(
                      iconForward,
                      'Forward 10 seconds',
                      () => s._seekBy(10),
                      size: compact && !_tall ? 48 : 72,
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  children: [
                    Text(formatTime(v.position), style: const TextStyle(fontSize: 12)),
                    Expanded(
                      child: Slider(
                        value: ms == 0 ? 0 : v.position.inMilliseconds.clamp(0, ms).toDouble(),
                        max: max(1, ms).toDouble(),
                        onChangeStart: (_) => s._hideTimer?.cancel(),
                        onChanged: (x) => s._c.seekTo(Duration(milliseconds: x.round())),
                        onChangeEnd: (_) => s._scheduleHide(),
                      ),
                    ),
                    Text('-${formatTime(v.duration - v.position)}', style: const TextStyle(fontSize: 12)),
                  ],
                ),
                if (!compact)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        action(iconSpeed, 'Speed (${v.playbackSpeed}×)', s._speedSheet),
                        action(
                          iconSubtitles,
                          s._subtitleChoice == null || s._subtitleChoice == 'Off'
                              ? 'Subtitles'
                              : trackLabel(s._subtitleChoice!),
                          s._subtitleSheet,
                        ),
                        action(iconAudio, 'Audio', s._audioSheet),
                        if (s._next != null) action(iconNext, 'Next episode', s._goNext),
                        action(
                          _fullscreen ? iconFullscreenExit : iconFullscreen,
                          _fullscreen ? 'Exit' : 'Full screen',
                          s._toggleFullscreen,
                        ),
                      ],
                    ),
                  )
                else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      // Filling the upright screen covers the pills below the video, so they move here.
                      if (_tall) ...[
                        if (s._next != null) RoundButton(iconNext, 'Next episode', s._goNext, size: 44),
                        RoundButton(iconSubtitles, 'Subtitles', s._subtitleSheet, size: 44),
                        RoundButton(iconAudio, 'Audio', s._audioSheet, size: 44),
                        RoundButton(iconSpeed, 'Speed', s._speedSheet, size: 44),
                      ],
                      RoundButton(iconFullscreen, 'Full screen', s._toggleFullscreen, size: _tall ? 44 : 40),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _LockedOverlay extends StatelessWidget {
  const _LockedOverlay({required this.state});
  final _PlayerPageState state;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: FilledButton.tonalIcon(
          onPressed: () => state.update(() => state._locked = false),
          icon: const SoftIcon(iconUnlock),
          label: const Text('Unlock'),
        ),
      ),
    ),
  );
}

class _RecapCard extends StatelessWidget {
  const _RecapCard({required this.lines, required this.onClose});
  final List<String> lines;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Positioned(
    left: Space.lg,
    top: 72,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Container(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.sm, Space.lg),
        decoration: BoxDecoration(color: const Color(0xEB0B1033), borderRadius: BorderRadius.circular(Radii.panel)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                SoftIcon(iconRecap, size: 18, color: context.c.accentText),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    'Where you left off',
                    style: TextStyle(fontWeight: FontWeight.w700, color: context.c.accentText),
                  ),
                ),
                RoundButton(iconClose, 'Close', onClose, size: 36),
              ],
            ),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(top: Space.xs),
                child: Text(
                  '“$l”',
                  style: const TextStyle(
                    fontFamily: subheadingFont,
                    fontStyle: FontStyle.italic,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _NextCard extends StatelessWidget {
  const _NextCard({
    required this.label,
    required this.title,
    required this.seconds,
    required this.onPlay,
    required this.onCancel,
  });
  final String label;
  final String title;
  final int seconds;
  final VoidCallback onPlay;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Container(
    width: 300,
    padding: const EdgeInsets.all(Space.lg),
    decoration: BoxDecoration(color: const Color(0xF20B1033), borderRadius: BorderRadius.circular(Radii.panel)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Next in $seconds s', style: TextStyle(fontSize: 12, color: context.c.muted)),
        const SizedBox(height: 2),
        Text(
          '$label · $title',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            FilledButton.icon(
              onPressed: onPlay,
              icon: SoftIcon(iconPlay, filled: true, color: context.c.onAccent),
              label: const Text('Play now'),
            ),
            const SizedBox(width: Space.sm),
            TextButton(onPressed: onCancel, child: const Text('Cancel')),
          ],
        ),
      ],
    ),
  );
}

/// Under the portrait video: title, quick settings, and the season's episodes.
class _Details extends StatelessWidget {
  const _Details({required this.state});
  final _PlayerPageState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final text = Theme.of(context).textTheme;
    final season = s.show.episodes.where((e) => e.season == s.ep.season).toList();
    final next = s._next;
    Widget pill(IconData icon, String label, VoidCallback onTap) => ActionChip(
      avatar: SoftIcon(icon, size: 18),
      label: Text(label),
      onPressed: onTap,
      shape: const StadiumBorder(),
      backgroundColor: context.c.raised,
      side: BorderSide.none,
    );
    return ColoredBox(
      color: context.c.background,
      child: ListView(
        padding: const EdgeInsets.all(Space.lg),
        children: [
          Text(s.ep.title, style: text.titleLarge),
          const SizedBox(height: Space.xs),
          Text(_subline(s.show, s.ep), style: subheading(context)),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              pill(
                iconSubtitles,
                s._subtitleChoice == null || s._subtitleChoice == 'Off' ? 'Subtitles' : trackLabel(s._subtitleChoice!),
                s._subtitleSheet,
              ),
              pill(iconAudio, 'Audio', s._audioSheet),
              pill(iconSpeed, '${s._c.value.playbackSpeed}×', s._speedSheet),
              pill(iconBookmarks, 'More', s._moreSheet),
            ],
          ),
          if (next != null) ...[
            const SizedBox(height: Space.xl),
            Text('Up next', style: text.titleMedium),
            const SizedBox(height: Space.sm),
            EpisodeTile(show: s.show, episode: next, onTap: s._goNext),
          ],
          if (season.length > 1) ...[
            const SizedBox(height: Space.lg),
            Text(s.ep.season == 0 ? 'Specials' : 'Season ${s.ep.season}', style: text.titleMedium),
            const SizedBox(height: Space.sm),
            for (final e in season)
              EpisodeTile(
                show: s.show,
                episode: e,
                current: e == s.ep,
                onTap: e == s.ep ? () {} : () => playEpisode(context, s.show, e, replace: true),
              ),
          ],
        ],
      ),
    );
  }
}

/// "Harbour Lights · S1 · E1"; for a movie or a video, whose only episode carries
/// the title, its category instead of the title twice.
String _subline(Show show, Episode ep) {
  final label = episodeLabel(show, ep);
  return label == show.title ? subtitleOf(show, ep) : '${show.title} · $label';
}

/// VLC names tracks like "English - [English]": show "English", or "Commentary · English" when the parts differ.
String trackLabel(String name) {
  final m = RegExp(r'^(.*?)\s*-\s*\[(.+)\]$').firstMatch(name);
  if (m == null) return name;
  final a = m.group(1)!.trim(), b = m.group(2)!.trim();
  return a.isEmpty || a == b ? b : '$a · $b';
}
