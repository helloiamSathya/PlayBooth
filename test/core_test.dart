import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playbooth/core/models.dart';
import 'package:playbooth/core/parser.dart';
import 'package:playbooth/core/progress.dart';
import 'package:playbooth/core/scanner.dart';
import 'package:playbooth/core/srt.dart';

void main() {
  test('episode numbers are read from common file names', () {
    void check(String file, int? season, int? number) {
      final e = parseEpisode(file);
      expect((e.season, e.number), (season, number), reason: file);
    }

    check('Northern Signal S02E03.mkv', 2, 3);
    check('show.name.s1e12.1080p.x265.mkv', 1, 12);
    check('Show 1x04 Title.mp4', 1, 4);
    check('[Group] Title - 12 [1080p].mkv', null, 12);
    check('Title Episode 7.mkv', null, 7);
    check('05 - Cold Start.mkv', null, 5);
    check('Quiet Meridian (2021).mkv', null, null);
    check('[Judas] Witch Watch - S01E01v2.mkv', 1, 1);
    expect(isSpecialFile('[Anime Time] Mirai Nikki OVA.mkv'), isTrue);
    expect(parseSeasonFolder('NC'), 0);
  });

  test('season folders and subtitle names', () {
    expect(parseSeasonFolder('Season 02'), 2);
    expect(parseSeasonFolder('Specials'), 0);
    expect(parseSeasonFolder('Northern Signal'), null);
    expect(subtitleLanguage('A S01E01.mkv', 'A S01E01.en.srt'), 'English');
    expect(subtitleLanguage('A S01E01.mkv', 'A S01E01.srt'), 'Subtitles');
    expect(subtitleLanguage('A 1.mkv', 'A 10.srt'), null);
  });

  test('show titles drop release tags and season markers', () {
    expect(showTitle('I.Have.a.Crush.at.Work.S01.1080p.AMZN.WEB-DL.DDP2.0.H.264-VARYG'),
        'I Have a Crush at Work');
    expect(showTitle('Northern Signal'), 'Northern Signal');
    expect(showTitle('Paper Orbit Season 2'), 'Paper Orbit');
    expect(showTitle('[Judas] Witch Watch (Season 01) [1080p][HEVC x265 10bit][Dual-Audio][Multi-Subs]'), 'Witch Watch');
    expect(showTitle('[neoDESU] Days with My Stepsister [Season 1] [BD 1080p x265 HEVC OPUS]'), 'Days with My Stepsister');
    expect(showTitle('[Anime Time] Mirai Nikki (Season 01 + OVA) [BD] [Dual Audio][1080p] The Future Diary'),
        'Mirai Nikki The Future Diary');
    expect(showTitle('[Rig] Kekkon Suru tte, Hontou desu ka S01 [1080p AV1 10-bit E-AC-3] (365 Days to the Wedding) [Multi-Subs]'),
        'Kekkon Suru tte, Hontou desu ka (365 Days to the Wedding)');
  });

  test('one show folder picked directly takes its category from the parent', () async {
    final root = await Directory.systemTemp.createTemp('pb');
    addTearDown(() => root.delete(recursive: true));
    final show = '${root.path}/03 - Anime/Crush.S01.1080p.WEB-DL';
    for (final e in [1, 2]) {
      await File('$show/Crush.S01E0$e.1080p.mkv').create(recursive: true);
    }
    final shows = await scanLibrary([show]);
    expect(shows.single.category, Category.anime);
    expect(shows.single.title, 'Crush');
    expect(shows.single.episodes.map((e) => e.number), [1, 2]);
  });

  test('a numbered category folder holds separate titles', () async {
    final root = await Directory.systemTemp.createTemp('pb');
    addTearDown(() => root.delete(recursive: true));
    for (final p in [
      '03 - Anime/[Judas] Witch Watch (Season 01) [1080p]/[Judas] Witch Watch - 01.mkv',
      '03 - Anime/[Judas] Witch Watch (Season 01) [1080p]/[Judas] Witch Watch - 02.mkv',
      '03 - Anime/[X] Mirai Nikki (Season 01 + OVA)/Season 01/[X] Mirai Nikki - 01.mkv',
      '03 - Anime/[X] Mirai Nikki (Season 01 + OVA)/OVA/[X] Mirai Nikki - 01.mkv',
    ]) {
      await File('${root.path}/$p').create(recursive: true);
    }
    final shows = await scanLibrary(['${root.path}/03 - Anime']);
    expect(shows.map((s) => s.title), ['Mirai Nikki', 'Witch Watch']);
    expect(shows.every((s) => s.category == Category.anime), isTrue);
    expect(shows.first.seasons, [1, 0]); // Specials (0) come last.
  });

  test('a category folder with a number after its name holds separate movies', () async {
    final root = await Directory.systemTemp.createTemp('pb');
    addTearDown(() => root.delete(recursive: true));
    for (final p in [
      'Series/Mad Men/Season 1/Mad Men S01E01.mkv',
      'Movies - 01/5. To 7 2014.mkv',
      'Movies - 01/Rain Man 1988.mkv',
      'Movies - 01/The Wait 2013.mkv',
      'Movies 2/Fresh 2022.mkv',
    ]) {
      await File('${root.path}/$p').create(recursive: true);
    }
    final shows = await scanLibrary([root.path]);
    final movies = shows.where((s) => s.category == Category.movies).toList();
    expect(movies.length, 4);
    expect(movies.every((s) => s.isSingle), isTrue);
    expect(shows.where((s) => s.category == Category.series).map((s) => s.title), ['Mad Men']);
    // Picked on its own, the folder is still Movies.
    final picked = await scanLibrary(['${root.path}/Movies - 01']);
    expect(picked.length, 3);
    expect(picked.every((s) => s.category == Category.movies), isTrue);
  });

  test('unnumbered folders beside season folders go to Specials', () async {
    final root = await Directory.systemTemp.createTemp('pb');
    addTearDown(() => root.delete(recursive: true));
    const show = 'Anime/[Anime Time] Code Geass Full Series [BD][Dual Audio][1080p]';
    for (final p in [
      'Code Geass Season 1/[Anime Time] Code Geass - 01.mkv',
      'Code Geass Season 2/[Anime Time] Code Geass R2 - 01.mkv',
      'Code Geass Akito the Exiled/[Anime Time] Code Geass Akito the Exiled - 01.mkv',
      'Movie/[Anime Time] Code Geass Lelouch of the Re;surrection.mkv',
    ]) {
      await File('${root.path}/$show/$p').create(recursive: true);
    }
    final s = (await scanLibrary([root.path])).single;
    expect(s.title, 'Code Geass');
    expect(s.episodes.map((e) => e.season), [1, 2, 0, 0]);
  });

  test('newest progress wins a merge', () {
    Progress at(int minutes, int updated) => Progress(
        position: Duration(minutes: minutes),
        duration: const Duration(minutes: 40),
        updated: updated);
    final out = merge({'a': at(5, 2), 'b': at(1, 1)}, {'a': at(9, 1), 'b': at(7, 3)});
    expect(out['a']!.position.inMinutes, 5);
    expect(out['b']!.position.inMinutes, 7);
  });

  test('recap returns the lines just before the position', () {
    final cues = parseSrt('1\n00:00:01,000 --> 00:00:02,000\nOne\n\n'
        '2\n00:00:05,000 --> 00:00:06,000\n<i>Two</i>\n\n'
        '3\n00:01:00,000 --> 00:01:01,000\nThree\n');
    expect(recap(cues, const Duration(seconds: 30)), ['One', 'Two']);
  });

  test('a library folder becomes categories, shows and episodes', () async {
    final root = await Directory.systemTemp.createTemp('marquee');
    addTearDown(() => root.delete(recursive: true));
    for (final path in [
      'Series/Northern Signal/Season 2/Northern Signal S02E01.mkv',
      'Series/Northern Signal/Season 1/Northern Signal S01E02.mkv',
      'Series/Northern Signal/Season 1/Northern Signal S01E01.mkv',
      'Series/Northern Signal/Season 1/Northern Signal S01E01.en.srt',
      'Series/Northern Signal/poster.jpg',
      'Anime/Orbit/[G] Orbit - 02.mkv',
      'Movies/Quiet Meridian (2021)/Quiet Meridian (2021).mkv',
      'Videos/clip.mp4',
    ]) {
      await File('${root.path}/$path').create(recursive: true);
    }

    final shows = await scanLibrary([root.path]);
    expect(shows.length, 4);
    final series = shows.firstWhere((s) => s.category == Category.series);
    expect(series.title, 'Northern Signal');
    expect(series.seasons, [1, 2]);
    expect(series.episodes.map((e) => (e.season, e.number)),
        [(1, 1), (1, 2), (2, 1)]);
    expect(series.episodes.first.subtitles.single.language, 'English');
    expect(series.episodes.first.key,
        'series/northern signal/season 1/northern signal s01e01.mkv');
    expect(series.poster, isNotNull);
  });
}
