import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playbooth/core/models.dart';
import 'package:playbooth/core/progress.dart';
import 'package:playbooth/core/store.dart';
import 'package:playbooth/main.dart';
import 'package:playbooth/ui/home_page.dart';
import 'package:playbooth/ui/theme.dart';
import 'package:playbooth/ui/widgets.dart';

Show _title(String id, {int episodes = 1}) => Show(
  id: id,
  category: episodes == 1 ? Category.movies : Category.series,
  title: id,
  episodes: [
    for (var i = 1; i <= episodes; i++)
      Episode(path: '$id$i', key: '$id$i', title: '$id $i', season: 1, number: episodes == 1 ? null : i),
  ],
);

Progress _at(int minutes, int updated, {bool watched = false}) => Progress(
  position: Duration(minutes: minutes),
  duration: const Duration(minutes: 100),
  updated: updated,
  watched: watched,
);

void main() {
  setUpAll(() => store = AppStore()..dataDir = Directory.systemTemp.createTempSync('pb'));

  setUp(() {
    store.roots = ['x'];
    store.progress = {};
  });

  test('finished titles come last, fewer at a time, and each gets its turn', () {
    final titles = [for (var i = 0; i < 10; i++) _title('new$i'), for (var i = 0; i < 4; i++) _title('done$i')];
    store.shows = titles;
    store.progress = {
      for (var i = 0; i < 4; i++) 'done${i}1': _at(0, i + 1, watched: true),
      'new31': _at(10, 50),
      'new71': _at(10, 60),
    };
    final first = [for (final s in slideshowTitles(store, titles, 0)) s.id];
    expect(first.take(2), ['new7', 'new3']);
    expect(first.take(10).toSet(), {for (var i = 0; i < 10; i++) 'new$i'});
    expect(first.skip(10), ['done0', 'done1']);
    expect([for (final s in slideshowTitles(store, titles, 1)) s.id].skip(10), ['done2', 'done3']);
  });

  test('a finished series starts over; one between episodes goes on', () {
    final s = _title('s', episodes: 3);
    expect(store.watchStateOf(s), WatchState.fresh);
    store.progress = {'s1': _at(0, 1, watched: true)};
    expect(store.watchStateOf(s), WatchState.watching);
    expect(store.playTarget(s).key, 's2');
    store.progress = {for (var i = 1; i < 4; i++) 's$i': _at(0, i, watched: true)};
    expect(store.watchStateOf(s), WatchState.finished);
    expect(store.playTarget(s).key, 's1');
  });

  testWidgets('the banner moves by itself and its button follows the watch history', (t) async {
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1280, 820);
    store.shows = [_title('done'), _title('fresh'), _title('half')];
    store.progress = {'done1': _at(0, 1, watched: true), 'half1': _at(10, 2)};
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(body: HomePage(onOpenLibrary: () {})),
      ),
    );
    Future<void> wait(int seconds) async {
      await t.pump(Duration(seconds: seconds));
      await t.pump(const Duration(seconds: 1));
      await t.pump();
    }

    String label() => t.widget<WatchButton>(find.byType(WatchButton)).label;
    expect(label(), 'Resume from 10:00');
    await wait(8);
    expect(label(), 'Play');
    await wait(8);
    expect(label(), 'Rewatch');
    await wait(8);
    expect(label(), 'Resume from 10:00');

    await t.tap(find.byTooltip('Previous title'));
    await wait(0);
    expect(label(), 'Rewatch');
    await t.flingFrom(const Offset(700, 200), const Offset(-300, 0), 1500);
    await wait(0);
    expect(label(), 'Resume from 10:00');

    // Nothing moves behind another page, such as the player.
    final home = t.element(find.byType(HomePage));
    Navigator.of(home).push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await wait(1);
    await wait(30);
    Navigator.of(home).pop();
    await wait(0);
    expect(label(), 'Resume from 10:00');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('on a phone a swipe moves the card, a held finger stops it, and the page below never jumps', (t) async {
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 780);
    store.shows = [_title('done'), _title('fresh, with a long name that needs two lines'), _title('half', episodes: 3)];
    store.progress = {'done1': _at(0, 1, watched: true), 'half1': _at(10, 2)};
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(body: HomePage(onOpenLibrary: () {})),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    String label() => t.widget<WatchButton>(find.byType(WatchButton)).label;
    final below = find.byType(Shelf).first;
    final top = t.getTopLeft(below).dy;
    final seen = <String>[];
    for (var i = 0; i < 3; i++) {
      seen.add(label());
      expect(t.getTopLeft(below).dy, top);
      await t.flingFrom(const Offset(250, 250), const Offset(-150, 0), 1200);
      await settle();
    }
    expect(seen, ['Resume', 'Play', 'Rewatch']);
    expect(label(), 'Resume');

    // A slow drag counts too.
    await t.timedDragFrom(const Offset(100, 250), const Offset(120, 0), const Duration(seconds: 2));
    await settle();
    expect(label(), 'Rewatch');

    final finger = await t.startGesture(const Offset(180, 250));
    await t.pump(const Duration(seconds: 20));
    await settle();
    expect(label(), 'Rewatch');
    await finger.cancel();
    await t.pump(const Duration(seconds: 8));
    await settle();
    expect(label(), 'Resume');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
