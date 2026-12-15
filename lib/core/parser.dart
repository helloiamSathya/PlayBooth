/// Pure file-name and folder-name rules. No dart:io, so all of it is testable.
library;

const videoExtensions = {
  'mkv',
  'mp4',
  'avi',
  'mov',
  'm4v',
  'webm',
  'ts',
  'm2ts',
  'wmv',
  'flv',
  'mpg',
  'mpeg',
  '3gp',
  'ogv',
  'vob',
  'rmvb',
};
const subtitleExtensions = {'srt', 'ass', 'ssa', 'vtt', 'sub'};

String extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

String baseName(String name) {
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? name : name.substring(0, dot);
}

final _brackets = RegExp(r'\[[^\]]*\]|\{[^}]*\}');
final _qualityParens = RegExp(r'\((?:[^)]*(?:\d{3,4}p|x26[45]|bluray|web)[^)]*)\)', caseSensitive: false);
final _quality = RegExp(
  r'\b(2160p|1080p|720p|480p|4k|x26[45]|h\.?26[45]|hevc|web-?dl|webrip|bluray|brrip|hdrip|hdtv|aac|10bit)\b.*$',
  caseSensitive: false,
);

/// Removes release-group tags, quality words and dot or underscore spacing.
String cleanName(String raw) {
  var s = raw.replaceAll(_brackets, ' ').replaceAll(_qualityParens, ' ');
  if (!s.trim().contains(' ')) s = s.replaceAll(RegExp(r'[._]+'), ' ');
  s = s.replaceAll('_', ' ').replaceAll(_quality, '');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.replaceAll(RegExp(r'^[-\s]+|[-\s]+$'), '');
}

class EpisodeInfo {
  const EpisodeInfo(this.season, this.number, this.title);
  final int? season;
  final int? number;

  /// Text after the episode marker, or the cleaned name when there is none.
  final String title;
}

EpisodeInfo parseEpisode(String fileName) {
  final name = cleanName(baseName(fileName));
  EpisodeInfo found(Match m, int? season, int number) {
    final rest = cleanName(name.substring(m.end));
    return EpisodeInfo(season, number, rest.isEmpty ? 'Episode $number' : rest);
  }

  int n(Match m, int group) => int.parse(m.group(group)!);

  var m = RegExp(r'\bS(\d{1,2})[ ._-]*E(\d{1,4})(?:v\d)?\b', caseSensitive: false).firstMatch(name);
  if (m != null) return found(m, n(m, 1), n(m, 2));

  m = RegExp(r'\b(\d{1,2})x(\d{2,3})\b').firstMatch(name);
  if (m != null) return found(m, n(m, 1), n(m, 2));

  m = RegExp(r'\b(?:Episode|Ep|E)[ ._-]*(\d{1,4})\b', caseSensitive: false).firstMatch(name);
  if (m != null) return found(m, null, n(m, 1));

  // Anime style: "Title - 12" or "Title - 12v2".
  m = RegExp(r' - (\d{1,4})(?:v\d)?(?=$| )').firstMatch(name);
  if (m != null) return found(m, null, n(m, 1));

  // "12 - Title", "12. Title" or just "12".
  m = RegExp(r'^(\d{1,3})(?:v\d)?(?=$| |\.|-)[ .\-]*').firstMatch(name);
  if (m != null) return found(m, null, n(m, 1));

  return EpisodeInfo(null, null, name.isEmpty ? baseName(fileName) : name);
}

/// Season number for a folder such as "Season 2", "S02" or "Specials".
int? parseSeasonFolder(String folder) {
  if (RegExp(
    r'^(specials?|ovas?|oads?|extras|bonus|nc|ncop|nced|creditless|featurettes)$',
    caseSensitive: false,
  ).hasMatch(folder.trim())) {
    return 0;
  }
  final m = RegExp(r'(?:^|\b)(?:season|series|s)[ ._-]*(\d{1,2})\b', caseSensitive: false).firstMatch(folder);
  return m == null ? null : int.parse(m.group(1)!);
}

const _languages = {
  'en': 'English',
  'eng': 'English',
  'english': 'English',
  'ta': 'Tamil',
  'tam': 'Tamil',
  'tamil': 'Tamil',
  'hi': 'Hindi',
  'hin': 'Hindi',
  'hindi': 'Hindi',
  'ja': 'Japanese',
  'jpn': 'Japanese',
  'japanese': 'Japanese',
  'te': 'Telugu',
  'tel': 'Telugu',
  'ml': 'Malayalam',
  'mal': 'Malayalam',
};

/// Language of "Video.en.srt" next to "Video.mkv"; null if it is not its file.
String? subtitleLanguage(String videoName, String subtitleName) {
  if (!subtitleExtensions.contains(extensionOf(subtitleName))) return null;
  final video = baseName(videoName).toLowerCase();
  final sub = baseName(subtitleName).toLowerCase();
  if (sub == video) return 'Subtitles';
  if (!sub.startsWith(video)) return null;
  final rest = sub.substring(video.length);
  if (!RegExp(r'^[ ._\-\[(]').hasMatch(rest)) return null;
  final tag = rest.replaceAll(RegExp(r'[ ._\-\[\]()]+'), ' ').trim();
  for (final word in tag.split(' ')) {
    final language = _languages[word];
    if (language != null) return language;
  }
  return tag.isEmpty ? 'Subtitles' : tag;
}

/// A show's display name from its folder: release tags and a trailing
/// season marker removed. "I.Have.a.Crush.S01.1080p.WEB-DL" -> "I Have a Crush".
String showTitle(String folder) {
  var s = cleanName(folder)
      // "(Season 01 + OVA)", "(S01)" and similar notes in brackets.
      .replaceAll(RegExp(r'\((?:[^)]*\b(?:season|S\d{1,2}|complete)\b[^)]*)\)', caseSensitive: false), ' ')
      // A bare "S01" or "S01-S03" anywhere in the name.
      .replaceAll(RegExp(r'\bS\d{1,2}(?:-S?\d{1,2})?\b', caseSensitive: false), ' ')
      .replaceFirst(RegExp(r'\s*-?\s*(Season \d+|Complete( Series)?|Full Series)$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  s = s.replaceAll(RegExp(r'^[-,\s]+|[-,\s]+$'), '');
  return s.isEmpty ? folder : s;
}

/// True for an OVA, OAD or special file, which belongs in Specials.
bool isSpecialFile(String fileName) =>
    RegExp(r'\b(OVA|OAD|Special|NCOP|NCED)\d*\b', caseSensitive: false).hasMatch(cleanName(baseName(fileName)));
