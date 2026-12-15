import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playbooth/core/frames.dart';
import 'package:playbooth/core/models.dart';
import 'package:playbooth/core/store.dart';

void main() {
  test('titles without a poster get a picture; each is tried once; an open player comes first', () async {
    final dir = Directory.systemTemp.createTempSync('pb');
    Show show(String id, {String? poster}) {
      final file = File('${dir.path}/$id.mkv')..writeAsStringSync('x');
      return Show(
        id: id,
        category: Category.movies,
        title: id,
        poster: poster,
        episodes: [Episode(path: file.path, key: id, title: id, season: 1, number: null)],
      );
    }

    final asked = <String>[];
    final store = AppStore()..dataDir = dir;
    store.shows = [show('good'), show('broken'), show('posted', poster: 'poster.jpg')];
    FrameGrabber.playersOpen.value = 1;
    FrameGrabber(
      store,
      grab: (path) async {
        asked.add(path.split('/').last);
        return path.contains('good') ? Uint8List.fromList([1, 2, 3]) : null;
      },
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(asked, isEmpty);

    FrameGrabber.playersOpen.value = 0;
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(asked, ['good.mkv', 'broken.mkv']);
    expect(store.frameOf(store.shows[0]), isNotNull);
    expect(store.wantsFrame(store.shows[1]), isFalse);

    // A rescan gives a new list; nothing is tried twice.
    store.update(() => store.shows = [...store.shows]);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(asked.length, 2);
    await store.saveNow();
  });
}
