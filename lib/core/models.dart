/// The four top-level folders inside a library root.
enum Category { series, anime, movies, videos }

extension CategoryLabel on Category {
  String get label => switch (this) {
    Category.series => 'Series',
    Category.anime => 'Anime',
    Category.movies => 'Movies',
    Category.videos => 'Videos',
  };
}

class Subtitle {
  const Subtitle(this.path, this.language);
  final String path;
  final String language;
}

class Episode {
  Episode({
    required this.path,
    required this.key,
    required this.title,
    required this.season,
    required this.number,
    this.subtitles = const [],
  });

  final String path;

  /// Path relative to the library root, lower case, with `/` separators.
  /// Identical on the phone and the PC, so sync matches on it.
  final String key;
  final String title;

  /// 0 means specials.
  final int season;

  /// Null when the file name carries no episode number.
  final int? number;
  final List<Subtitle> subtitles;
}

class Show {
  Show({required this.id, required this.category, required this.title, required this.episodes, this.poster});

  final String id;
  final Category category;
  final String title;
  final String? poster;

  /// Sorted by season, then number, then name.
  final List<Episode> episodes;

  bool get isSingle => episodes.length == 1;

  /// Season numbers in order, with Specials (season 0) last.
  List<int> get seasons =>
      {for (final e in episodes) e.season}.toList()
        ..sort((a, b) => (a == 0 ? 1 << 20 : a).compareTo(b == 0 ? 1 << 20 : b));
}
