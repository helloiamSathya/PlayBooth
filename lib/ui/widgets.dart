import 'dart:io';
import 'dart:math';
import 'dart:ui' show ImageFilter, PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/models.dart';
import '../core/progress.dart';
import '../core/store.dart';
import 'theme.dart';

/// Soft, rounded icon used everywhere: Material Symbols Rounded.
class SoftIcon extends StatelessWidget {
  const SoftIcon(this.icon, {super.key, this.size = 24, this.filled = false, this.color});
  final IconData icon;
  final double size;
  final bool filled;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      Icon(icon, size: size, fill: filled ? 1 : 0, weight: 450, grade: 0, opticalSize: size, color: color);
}

/// Thin amber bar showing how much of a video is watched.
class ProgressLine extends StatelessWidget {
  const ProgressLine(this.fraction, {super.key});
  final double fraction;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${(fraction * 100).round()}% watched',
    child: ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: LinearProgressIndicator(
        value: fraction,
        minHeight: 4,
        backgroundColor: context.c.track,
        color: context.c.accentText,
      ),
    ),
  );
}

int _seed(String s) => s.codeUnits.fold(7, (a, c) => (a * 31 + c) & 0x7fffffff);

/// Poster, else a frame captured from the video, else a designed cover.
class Cover extends StatelessWidget {
  const Cover({
    super.key,
    required this.show,
    required this.store,
    this.subtitle,
    this.titleSize = 15,
    this.landscape = false,
    this.showTitle = true,
    this.cacheWidth = 600,
  });

  final int cacheWidth;
  final Show show;
  final AppStore store;
  final String? subtitle;
  final double titleSize;
  final bool landscape;

  /// False for small thumbnails, where the title would sit under other marks.
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final image = show.poster ?? store.frameOf(show);
    // A poster carries its own title; a frame taken from the video does not.
    final printed = show.poster != null;
    final color = AppColors.covers[_seed(show.title) % AppColors.covers.length];
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.card),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: color),
          if (image == null)
            CustomPaint(painter: _PatternPainter(_seed(show.title), color))
          else
            Image.file(
              File(image),
              fit: BoxFit.cover,
              // Wide tiles show a poster's artwork, above the title printed on most posters.
              alignment: landscape && printed ? const Alignment(0, -0.6) : Alignment.center,
              cacheWidth: cacheWidth,
              errorBuilder: (_, _, _) => CustomPaint(painter: _PatternPainter(_seed(show.title), color)),
            ),
          if (!printed || landscape)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.45, 1],
                  colors: [Color(0x00000000), Color(0xCC000000)],
                ),
              ),
            ),
          if ((!printed || landscape) && showTitle)
            Padding(
              padding: const EdgeInsets.all(Space.md),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    show.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: titleSize,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                      color: Colors.white,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: subheadingFont,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                        color: Color(0xFFE4E8F0),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Wide artwork behind a title. A portrait poster is never stretched across the
/// width: it stands at the right at its own shape, over a blurred copy of itself.
class Backdrop extends StatelessWidget {
  const Backdrop({super.key, required this.show, required this.store});
  final Show show;
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final image = show.poster ?? store.frameOf(show);
    final bg = context.c.background;
    final clear = bg.withValues(alpha: 0);
    return Stack(
      fit: StackFit.expand,
      children: [
        // The artwork stops a pixel short, or its edge shows as a line under the fade.
        if (image == null || show.poster == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 1),
            child: Cover(show: show, store: store, landscape: true, showTitle: false, cacheWidth: 1600),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 1),
            child: ClipRect(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 36, sigmaY: 36),
                child: Image.file(File(image), fit: BoxFit.cover, cacheWidth: 200),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(
                stops: [0, 0.35, 0.85, 1],
                colors: [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
              ).createShader(r),
              child: FractionallySizedBox(
                widthFactor: 0.5,
                heightFactor: 1,
                child: Image.file(
                  File(image),
                  fit: BoxFit.cover,
                  alignment: const Alignment(0, -0.5),
                  cacheWidth: 1000,
                ),
              ),
            ),
          ),
        ],
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              stops: const [0, 0.35, 0.75],
              colors: [bg.withValues(alpha: 0.92), bg.withValues(alpha: 0.7), clear],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, 0.2, 0.6, 1],
              colors: [bg.withValues(alpha: 0.6), clear, clear, bg],
            ),
          ),
        ),
      ],
    );
  }
}

/// Loads the pictures the next slide will need, so it does not fade in empty: [Backdrop] when wide, else [Cover].
void precacheBackdrop(BuildContext context, Show show, AppStore store, {required bool wide}) {
  final image = show.poster ?? store.frameOf(show);
  if (image == null) return;
  for (final width
      in !wide
          ? const [1000]
          : show.poster == null
          ? const [1600]
          : const [200, 1000]) {
    precacheImage(ResizeImage(FileImage(File(image)), width: width), context, onError: (_, _) {});
  }
}

/// The main button: Play, Resume or Rewatch, in the strongest contrast of the theme.
class WatchButton extends StatelessWidget {
  const WatchButton({super.key, required this.label, required this.onPressed, this.icon = iconPlay});
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: context.c.text,
      foregroundColor: context.c.background,
      padding: const EdgeInsets.symmetric(horizontal: Space.lg),
    ),
    icon: SoftIcon(icon, filled: true, size: 28, color: context.c.background),
    label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}

/// Grows a little under the mouse, so a row of posters answers the pointer.
class HoverLift extends StatefulWidget {
  const HoverLift({super.key, required this.child});
  final Widget child;

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  bool _over = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _over = true),
    onExit: (_) => setState(() => _over = false),
    child: AnimatedScale(
      scale: _over ? 1.06 : 1,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

/// A poster that opens its title.
class PosterTile extends StatelessWidget {
  const PosterTile({super.key, required this.show, required this.store, required this.onTap, this.subtitle});
  final Show show;
  final AppStore store;
  final VoidCallback onTap;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => HoverLift(
    child: Tap(
      label: show.title,
      onTap: onTap,
      child: Cover(show: show, store: store, subtitle: subtitle),
    ),
  );
}

/// Concentric rings, dots or diagonal lines, chosen and placed per title.
class _PatternPainter extends CustomPainter {
  _PatternPainter(this.seed, this.base);
  final int seed;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Random(seed);
    final hsl = HSLColor.fromColor(base);
    final line = Paint()
      ..color = hsl.withLightness(min(hsl.lightness + 0.22, 0.75)).toColor().withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    final kind = seed % 3;
    final c = Offset(size.width * (0.55 + r.nextDouble() * 0.4), size.height * (0.1 + r.nextDouble() * 0.3));
    if (kind == 0) {
      for (var d = 18.0; d < size.longestSide * 1.2; d += 18) {
        canvas.drawCircle(c, d, line);
      }
    } else if (kind == 1) {
      final dot = Paint()..color = line.color;
      for (var y = 10.0; y < size.height * 0.7; y += 16) {
        for (var x = 10.0; x < size.width; x += 16) {
          final d = (Offset(x, y) - c).distance;
          canvas.drawCircle(Offset(x, y), max(0.8, 4 - d / 40), dot);
        }
      }
    } else {
      for (var x = -size.height; x < size.width; x += 16) {
        canvas.drawLine(Offset(x, 0), Offset(x + size.height * 0.8, size.height * 0.8), line);
      }
    }
  }

  @override
  bool shouldRepaint(_PatternPainter old) => old.seed != seed;
}

/// The PlayBooth mark, drawn from the geometry of assets/logo/PlayBooth-Logo-01.
/// The square is white on dark backgrounds and navy on light ones.
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 40, this.square});
  final double size;
  final Color? square;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'PlayBooth',
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _LogoPainter(square ?? context.c.logoSquare)),
    ),
  );
}

class _LogoPainter extends CustomPainter {
  _LogoPainter(this.square);
  final Color square;

  @override
  void paint(Canvas canvas, Size size) {
    // The mark spans x 294–686 and y 367–645 of the 1000-unit artboard.
    final s = size.width / 440;
    canvas.scale(s);
    canvas.translate(-280, -286);
    Paint stroke(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = 36
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final blue = stroke(AppColors.brandBlue);
    canvas.drawLine(const Offset(667.7, 614.2), const Offset(480.7, 506.3), blue);
    canvas.drawRect(const Rect.fromLTWH(312.7, 385.5, 241.6, 241.6), stroke(square));
    canvas.drawPath(
      Path()
        ..moveTo(480.7, 506.3)
        ..lineTo(667.7, 398.3)
        ..lineTo(667.7, 614.2),
      blue,
    );
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.square != square;
}

/// Logo mark plus the PlayBooth name.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'PlayBooth',
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LogoMark(size: size),
        SizedBox(width: size * 0.3),
        Text(
          'PlayBooth',
          style: TextStyle(
            fontFamily: headingFont,
            fontWeight: FontWeight.w700,
            fontSize: size * 0.7,
            letterSpacing: -0.2,
            color: context.c.text,
          ),
        ),
      ],
    ),
  );
}

String formatTime(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

String timeLeft(Progress p) {
  final left = p.duration - p.position;
  return left.inMinutes >= 60
      ? '${left.inHours} h ${(left.inMinutes % 60).toString().padLeft(2, '0')} min left'
      : '${max(1, left.inMinutes)} min left';
}

/// The line under a title: "S1 · E2", or "Movie" / "Video" for a title that is one file.
String subtitleOf(Show s, Episode e) {
  if (s.isSingle && s.category == Category.movies) return 'Movie';
  if (s.isSingle && s.category == Category.videos) return 'Video';
  return episodeLabel(s, e);
}

String episodeLabel(Show s, Episode e) {
  if (s.category == Category.movies || s.category == Category.videos) return e.title;
  final n = e.number == null ? '' : 'E${e.number}';
  // A file without an episode number goes by its title.
  if (n.isEmpty) return e.title;
  return s.seasons.length > 1 || e.season != 1 ? 'S${e.season} · $n' : n;
}

/// Lets a sideways row be dragged with the mouse as well as by touch. On Windows Flutter leaves the mouse out.
class DragScroll extends MaterialScrollBehavior {
  const DragScroll();

  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}

/// A heading plus a horizontal row. On Windows, arrows at the sides move it.
class Shelf extends StatefulWidget {
  const Shelf({super.key, required this.title, required this.height, required this.children, this.inset = Space.lg});
  final double inset;
  final String title;
  final double height;
  final List<Widget> children;

  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  final _scroll = ScrollController();
  bool _before = false, _after = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Shows an arrow only where there is more to see.
  bool _update(ScrollMetrics m) {
    final before = m.extentBefore > 1, after = m.extentAfter > 1;
    if (before != _before || after != _after) {
      setState(() {
        _before = before;
        _after = after;
      });
    }
    return false;
  }

  /// Moves by most of a screen, so the last title seen stays in view.
  void _move(int direction) {
    final p = _scroll.position;
    _scroll.animateTo(
      (p.pixels + direction * p.viewportDimension * 0.8).clamp(p.minScrollExtent, p.maxScrollExtent),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _arrow(IconData icon, String label, int direction) => Align(
    alignment: direction < 0 ? Alignment.centerLeft : Alignment.centerRight,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.xs),
      child: RoundButton(icon, label, () => _move(direction), background: context.c.background.withValues(alpha: 0.85)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final arrows = Theme.of(context).platform == TargetPlatform.windows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.inset),
          child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
        ),
        const SizedBox(height: Space.md),
        SizedBox(
          height: widget.height,
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              NotificationListener<ScrollMetricsNotification>(
                onNotification: (n) => _update(n.metrics),
                child: NotificationListener<ScrollUpdateNotification>(
                  onNotification: (n) => _update(n.metrics),
                  child: ScrollConfiguration(
                    behavior: const DragScroll(),
                    child: ListView.separated(
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      padding: EdgeInsets.symmetric(horizontal: widget.inset),
                      itemCount: widget.children.length,
                      separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
                      itemBuilder: (_, i) => widget.children[i],
                    ),
                  ),
                ),
              ),
              if (arrows && _before) _arrow(iconLeft, 'Previous titles', -1),
              if (arrows && _after) _arrow(iconRight, 'More titles', 1),
            ],
          ),
        ),
      ],
    );
  }
}

/// A rounded, ripple-on-press surface for anything clickable.
class Tap extends StatelessWidget {
  const Tap({super.key, required this.onTap, required this.child, this.label, this.onLongPress});
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;
  final String? label;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.card),
        onTap: onTap,
        onLongPress: onLongPress,
        child: child,
      ),
    ),
  );
}

/// Round icon button with a 48 px target and a tooltip.
class RoundButton extends StatelessWidget {
  const RoundButton(
    this.icon,
    this.label,
    this.onPressed, {
    super.key,
    this.size = 48,
    this.filled = false,
    this.background,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final double size;
  final bool filled;
  final Color? background;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Material(
      color: background ?? Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: size,
          height: size,
          child: Center(
            child: SoftIcon(icon, size: size * 0.5, filled: filled, color: context.c.text),
          ),
        ),
      ),
    ),
  );
}

const iconPlay = Symbols.play_arrow_rounded;
const iconPause = Symbols.pause_rounded;
const iconHome = Symbols.home_rounded;
const iconSearch = Symbols.search_rounded;
const iconLibrary = Symbols.video_library_rounded;
const iconFolder = Symbols.folder_open_rounded;
const iconBack = Symbols.arrow_back_rounded;
const iconCheck = Symbols.check_circle_rounded;
const iconSubtitles = Symbols.subtitles_rounded;
const iconAudio = Symbols.graphic_eq_rounded;
const iconNext = Symbols.skip_next_rounded;
const iconPrevious = Symbols.skip_previous_rounded;
const iconReplay = Symbols.replay_10_rounded;
const iconForward = Symbols.forward_10_rounded;
const iconFullscreen = Symbols.fullscreen_rounded;
const iconFullscreenExit = Symbols.fullscreen_exit_rounded;
const iconLock = Symbols.lock_rounded;
const iconUnlock = Symbols.lock_open_right_rounded;
const iconTimer = Symbols.bedtime_rounded;
const iconSpeed = Symbols.speed_rounded;
const iconBookmark = Symbols.bookmark_add_rounded;
const iconBookmarks = Symbols.bookmarks_rounded;
const iconMore = Symbols.more_horiz_rounded;
const iconSync = Symbols.sync_rounded;
const iconRefresh = Symbols.refresh_rounded;
const iconClose = Symbols.close_rounded;
const iconSkip = Symbols.fast_forward_rounded;
const iconRecap = Symbols.history_rounded;
const iconVolume = Symbols.volume_up_rounded;
const iconBrightness = Symbols.light_mode_rounded;
const iconSeries = Symbols.live_tv_rounded;
const iconAnime = Symbols.auto_awesome_rounded;
const iconMovie = Symbols.movie_rounded;
const iconVideo = Symbols.smart_display_rounded;
const iconAdd = Symbols.add_rounded;
const iconInfo = Symbols.info_rounded;
const iconExpand = Symbols.keyboard_arrow_down_rounded;
const iconRewatch = Symbols.replay_rounded;
const iconLeft = Symbols.chevron_left_rounded;
const iconRight = Symbols.chevron_right_rounded;
const iconDelete = Symbols.delete_rounded;
const iconNight = Symbols.nights_stay_rounded;
const iconRemove = Symbols.remove_rounded;
