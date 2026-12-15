import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'store.dart';

/// Takes a picture from each title that has no poster, one title at a time.
/// Waits while a video is open, so playback gets the whole machine.
class FrameGrabber {
  FrameGrabber(this.store, {Future<Uint8List?> Function(String path)? grab}) : _grab = grab ?? grabFrame {
    store.addListener(_run);
    playersOpen.addListener(_run);
    _run();
  }

  static final playersOpen = ValueNotifier(0);

  final AppStore store;
  final Future<Uint8List?> Function(String path) _grab;
  bool _running = false;
  List<Show>? _finished; // The scan result already worked through.

  Future<void> _run() async {
    if (_running || store.scanning || playersOpen.value > 0 || identical(store.shows, _finished)) return;
    _running = true;
    final shows = store.shows;
    try {
      for (final show in shows) {
        if (playersOpen.value > 0 || !identical(store.shows, shows)) return;
        if (!store.wantsFrame(show)) continue;
        final files = [for (final e in show.episodes) File(e.path)].where((f) => f.existsSync()).toList();
        if (files.isEmpty) continue;
        // Noted before trying: a damaged file that closes the app is not tried again at the next start.
        await store.markFrameTried(show);
        // The first file can be a DVD menu or a short notice: the largest one is the real thing.
        final largest = files.reduce((a, b) => b.lengthSync() > a.lengthSync() ? b : a);
        for (final path in {files.first.path, largest.path}) {
          try {
            final image = await _grab(path);
            if (image == null) continue;
            await store.saveFrame(show, image);
            break;
          } catch (e) {
            debugPrint('No picture from $path: $e');
          }
        }
      }
      _finished = shows;
    } finally {
      _running = false;
      // A scan or a closed player may have asked while this was busy.
      if (!identical(store.shows, _finished)) Future(_run);
    }
  }
}

/// How far into the video to look: past the opening, before anything is given away.
const _places = [0.18, 0.27, 0.36];

/// A JPEG from the video at [path], or null when none can be read.
/// Several moments are tried. The largest file wins, as black and blurred pictures compress to very little.
Future<Uint8List?> grabFrame(String path) async {
  if (Platform.isAndroid) {
    return const MethodChannel('playbooth/frames').invokeMethod<Uint8List>('grab', {'path': path, 'places': _places});
  }
  if (!Platform.isWindows) return null;
  final dir = await Directory.systemTemp.createTemp('playbooth');
  try {
    final out = dir.path;
    return await Isolate.run(() => _grabWithVlc(path, out));
  } finally {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }
}

typedef _Ptr = Pointer<Void>;

/// Plays a moment of the video without a window or sound, with VLC's own "scene" filter saving pictures.
Uint8List? _grabWithVlc(String path, String out) {
  final vlc = DynamicLibrary.open('libvlc.dll');
  final create = vlc
      .lookupFunction<_Ptr Function(Int, Pointer<Pointer<Utf8>>), _Ptr Function(int, Pointer<Pointer<Utf8>>)>(
        'libvlc_new',
      );
  final openMedia = vlc.lookupFunction<_Ptr Function(_Ptr, Pointer<Utf8>), _Ptr Function(_Ptr, Pointer<Utf8>)>(
    'libvlc_media_new_path',
  );
  final option = vlc.lookupFunction<Void Function(_Ptr, Pointer<Utf8>), void Function(_Ptr, Pointer<Utf8>)>(
    'libvlc_media_add_option',
  );
  final parse = vlc.lookupFunction<Int Function(_Ptr, Int, Int), int Function(_Ptr, int, int)>(
    'libvlc_media_parse_with_options',
  );
  final length = vlc.lookupFunction<Int64 Function(_Ptr), int Function(_Ptr)>('libvlc_media_get_duration');
  final newPlayer = vlc.lookupFunction<_Ptr Function(_Ptr), _Ptr Function(_Ptr)>('libvlc_media_player_new_from_media');
  final play = vlc.lookupFunction<Int Function(_Ptr), int Function(_Ptr)>('libvlc_media_player_play');
  void Function(_Ptr) call(String name) => vlc.lookupFunction<Void Function(_Ptr), void Function(_Ptr)>(name);
  final stop = call('libvlc_media_player_stop');
  final freePlayer = call('libvlc_media_player_release');
  final freeMedia = call('libvlc_media_release');
  final free = call('libvlc_release');

  bool waitFor(bool Function() done, int ms) {
    for (var waited = 0; waited < ms; waited += 50) {
      if (done()) return true;
      sleep(const Duration(milliseconds: 50));
    }
    return done();
  }

  return using((arena) {
    Pointer<Utf8> text(String s) => s.toNativeUtf8(allocator: arena);
    final options = [
      '--quiet',
      '--no-audio',
      '--no-spu',
      '--vout=dummy',
      '--avcodec-hw=none',
      '--video-filter=scene',
      '--scene-format=jpg',
      '--scene-width=1280',
      '--scene-ratio=8',
      '--scene-prefix=f',
      '--scene-path=$out',
    ];
    final argv = arena<Pointer<Utf8>>(options.length);
    for (var i = 0; i < options.length; i++) {
      argv[i] = text(options[i]);
    }
    final engine = create(options.length, argv);
    if (engine == nullptr) return null;
    try {
      final probe = openMedia(engine, text(path));
      if (probe == nullptr) return null;
      parse(probe, 0, 8000);
      waitFor(() => length(probe) > 0, 8000);
      final ms = length(probe);
      freeMedia(probe);

      for (final place in _places) {
        // Without a length, one minute in is a fair guess.
        final at = ms > 0 ? ms * place / 1000 : 60 + place;
        final media = openMedia(engine, text(path));
        option(media, text(':start-time=${at.toStringAsFixed(1)}'));
        final player = newPlayer(media);
        freeMedia(media);
        final before = Directory(out).listSync().length;
        play(player);
        final found = waitFor(() => Directory(out).listSync().length >= before + 2, 8000);
        stop(player);
        freePlayer(player);
        // Each round numbers its files from the start again: set them aside.
        for (final f in Directory(out).listSync().whereType<File>()) {
          final name = f.uri.pathSegments.last;
          if (name.startsWith('f')) f.renameSync('$out\\${(place * 100).round()}$name');
        }
        if (!found) break;
      }
    } finally {
      free(engine);
    }
    final pictures = Directory(out).listSync().whereType<File>().toList()
      ..sort((a, b) => b.lengthSync().compareTo(a.lengthSync()));
    if (pictures.isEmpty || pictures.first.lengthSync() < _plain) return null;
    return pictures.first.readAsBytesSync();
  });
}

/// A 1280-wide JPEG smaller than this is a black or single-colour screen.
const _plain = 14000;
