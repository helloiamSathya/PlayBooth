// Prints what PlayBooth makes of a folder, without opening the app.
// Usage: dart run tool/scan_preview.dart "D:\Media"
import 'package:playbooth/core/models.dart';
import 'package:playbooth/core/scanner.dart';

Future<void> main(List<String> roots) async {
  for (final s in await scanLibrary(roots)) {
    final subs = s.episodes.where((e) => e.subtitles.isNotEmpty).length;
    print('${s.category.label.padRight(7)} ${s.title}  '
        '(${s.episodes.length} videos, seasons ${s.seasons}, $subs with subtitle files, poster: ${s.poster != null})');
    for (final e in s.episodes.take(2)) {
      print('          S${e.season} E${e.number} ${e.title}');
    }
  }
}
