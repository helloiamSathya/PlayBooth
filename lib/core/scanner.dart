import 'dart:io';

import 'models.dart';
import 'parser.dart';

const _posterNames = ['poster', 'folder', 'cover'];
const _imageExtensions = {'jpg', 'jpeg', 'png', 'webp'};

String _name(FileSystemEntity e) => e.path.split(RegExp(r'[\\/]')).lastWhere((s) => s.isNotEmpty);

Future<List<FileSystemEntity>> _list(Directory d) async {
  try {
    final all = await d.list(followLinks: false).toList();
    return all.where((e) => !_name(e).startsWith('.')).toList()
      ..sort((a, b) => _name(a).toLowerCase().compareTo(_name(b).toLowerCase()));
  } on FileSystemException {
    return const []; // Unreadable folders, e.g. Android/data, are skipped.
  }
}

/// "Anime", "03 - Anime", "Movies - 01" and "TV Shows" all name a category.
Category? _categoryOf(String folder) => switch (folder
    .toLowerCase()
    .replaceFirst(RegExp(r'^\d+\s*[-_.]?\s*'), '')
    .replaceFirst(RegExp(r'\s*[-_.(]?\s*\d+\)?$'), '')
    .trim()) {
  'series' || 'tv' || 'tv shows' => Category.series,
  'anime' => Category.anime,
  'movies' || 'movie' => Category.movies,
  'videos' || 'video' => Category.videos,
  _ => null,
};

/// Scans every library root. Shows with the same category and title in two
/// roots (phone storage and SD card) are merged.
Future<List<Show>> scanLibrary(List<String> roots) async {
  final shows = <String, Show>{};
  void add(Show s) {
    if (s.episodes.isEmpty) return;
    final old = shows[s.id];
    if (old == null) {
      shows[s.id] = s;
      return;
    }
    final keys = {for (final e in old.episodes) e.key};
    old.episodes.addAll(s.episodes.where((e) => !keys.contains(e.key)));
    _sort(old.episodes);
  }

  for (final root in roots) {
    final dir = Directory(root);
    if (!await dir.exists()) continue;
    // The user may pick "Media" or a category folder such as "Anime" itself.
    final own = _categoryOf(_name(dir));
    if (own != null) {
      await _scanCategory(dir, own, '${own.name}/', add);
      continue;
    }
    final children = await _list(dir);
    final hasCategories = children.any((c) => c is Directory && _categoryOf(_name(c)) != null);
    final hasVideos = children.any(
      (c) =>
          (c is File && videoExtensions.contains(extensionOf(_name(c)))) ||
          (c is Directory && parseSeasonFolder(_name(c)) != null),
    );
    if (!hasCategories && hasVideos) {
      // One show picked directly, e.g. "Anime/Show Name" or a season folder.
      final category = _categoryOf(_name(dir.parent)) ?? Category.series;
      final title = showTitle(_name(dir));
      add(await _show(dir, category, title, '${category.name}/${_name(dir)}/'));
      continue;
    }
    final loose = <File>[];
    for (final child in children) {
      if (child is File) {
        loose.add(child);
        continue;
      }
      if (child is! Directory) continue;
      final category = _categoryOf(_name(child));
      if (category != null) {
        await _scanCategory(child, category, '${category.name}/', add);
      } else {
        // A folder outside any category: a series if its files are numbered.
        final guess = await _show(child, Category.series, showTitle(_name(child)), 'series/${_name(child)}/');
        final numbered = guess.episodes.where((e) => e.number != null).length;
        add(
          numbered * 2 >= guess.episodes.length && guess.episodes.length > 1
              ? guess
              : await _show(child, Category.videos, _name(child), 'videos/${_name(child)}/'),
        );
      }
    }
    _videosFrom(loose, 'videos/').forEach(add);
  }
  return shows.values.toList()..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
}

Future<void> _scanCategory(Directory dir, Category category, String prefix, void Function(Show) add) async {
  final loose = <File>[];
  for (final child in await _list(dir)) {
    if (child is Directory) {
      add(await _show(child, category, showTitle(_name(child)), '$prefix${_name(child)}/'));
    } else if (child is File) {
      loose.add(child);
    }
  }
  // A video lying directly in a category folder is its own title.
  _looseTitles(loose, category, prefix).forEach(add);
}

/// Loose videos outside any category land in Videos, each as its own title.
Iterable<Show> _videosFrom(List<File> files, String prefix) => _looseTitles(files, Category.videos, prefix);

Iterable<Show> _looseTitles(List<File> files, Category category, String prefix) sync* {
  for (final file in files) {
    if (!videoExtensions.contains(extensionOf(_name(file)))) continue;
    final title = cleanName(baseName(_name(file)));
    final key = '$prefix${_name(file)}'.toLowerCase();
    yield Show(
      id: '${category.name}/${title.toLowerCase()}',
      category: category,
      title: title,
      poster: _imageNamed(files, baseName(_name(file))),
      episodes: [_episode(file, key, title, 1, null, files)],
    );
  }
}

Future<Show> _show(Directory dir, Category category, String title, String prefix) async {
  final episodes = <Episode>[];
  String? poster;

  Future<void> walk(Directory d, String path, int? season) async {
    final children = await _list(d);
    final files = children.whereType<File>().toList();
    final dirs = children.whereType<Directory>().toList();
    poster ??= _posterIn(files);
    final subs = [...files];
    for (final s in dirs) {
      if (RegExp(r'^sub(s|titles)?$', caseSensitive: false).hasMatch(_name(s))) {
        subs.addAll((await _list(s)).whereType<File>());
      }
    }
    for (final f in files) {
      final name = _name(f);
      if (!videoExtensions.contains(extensionOf(name))) continue;
      final key = '$path$name'.toLowerCase();
      final numbered = category == Category.series || category == Category.anime;
      if (numbered) {
        final info = parseEpisode(name);
        final s = info.season ?? (isSpecialFile(name) ? 0 : season ?? 1);
        episodes.add(_episode(f, key, info.title, s, info.number, subs));
      } else {
        episodes.add(_episode(f, key, cleanName(baseName(name)), 1, null, subs));
      }
    }
    // Beside numbered season folders, an unnumbered one ("Movie", a spin-off)
    // is extra material, so it goes to Specials rather than into Season 1.
    final seasons = {for (final s in dirs) s: parseSeasonFolder(_name(s))};
    final hasSeasons = seasons.values.any((n) => n != null && n > 0);
    for (final s in dirs) {
      await walk(s, '$path${_name(s)}/', seasons[s] ?? (hasSeasons ? 0 : season));
    }
  }

  await walk(dir, prefix, null);
  _sort(episodes);
  return Show(
    id: '${category.name}/${title.toLowerCase()}',
    category: category,
    title: title,
    poster: poster,
    episodes: episodes,
  );
}

void _sort(List<Episode> episodes) => episodes.sort((a, b) {
  // Specials (season 0) go after the numbered seasons.
  final sa = a.season == 0 ? 999 : a.season;
  final sb = b.season == 0 ? 999 : b.season;
  if (sa != sb) return sa.compareTo(sb);
  final n = (a.number ?? 1 << 30).compareTo(b.number ?? 1 << 30);
  return n != 0 ? n : a.key.compareTo(b.key);
});

Episode _episode(File file, String key, String title, int season, int? number, List<File> siblings) {
  final name = _name(file);
  return Episode(
    path: file.path,
    key: key,
    title: title,
    season: season,
    number: number,
    subtitles: [
      for (final s in siblings)
        if (subtitleLanguage(name, _name(s)) case final language?) Subtitle(s.path, language),
    ],
  );
}

String? _imageNamed(List<File> files, String base) {
  for (final f in files) {
    if (_imageExtensions.contains(extensionOf(_name(f))) && baseName(_name(f)).toLowerCase() == base.toLowerCase()) {
      return f.path;
    }
  }
  return null;
}

String? _posterIn(List<File> files) {
  for (final wanted in _posterNames) {
    final found = _imageNamed(files, wanted);
    if (found != null) return found;
  }
  return null;
}
