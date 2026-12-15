/// A minimal SRT/VTT reader, used for the "Where was I?" recap.
library;

class Cue {
  const Cue(this.start, this.end, this.text);
  final Duration start;
  final Duration end;
  final String text;
}

final _time = RegExp(r'(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{3})\s*-->\s*(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{3})');

List<Cue> parseSrt(String content) {
  final cues = <Cue>[];
  for (final block in content.replaceAll('\r', '').split(RegExp(r'\n\s*\n'))) {
    final lines = block.split('\n');
    final i = lines.indexWhere(_time.hasMatch);
    if (i < 0) continue;
    final m = _time.firstMatch(lines[i])!;
    Duration at(int g) => Duration(
      hours: int.parse(m.group(g) ?? '0'),
      minutes: int.parse(m.group(g + 1)!),
      seconds: int.parse(m.group(g + 2)!),
      milliseconds: int.parse(m.group(g + 3)!),
    );
    final text = lines.skip(i + 1).join(' ').replaceAll(RegExp(r'<[^>]*>|\{[^}]*\}'), '').trim();
    if (text.isNotEmpty) cues.add(Cue(at(1), at(5), text));
  }
  return cues;
}

/// The last [count] lines spoken before [position].
List<String> recap(List<Cue> cues, Duration position, {int count = 3}) {
  final before = [
    for (final c in cues)
      if (c.start < position) c.text,
  ];
  return before.length <= count ? before : before.sublist(before.length - count);
}
