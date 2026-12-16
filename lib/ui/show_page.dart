import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/store.dart';
import '../main.dart';
import 'player_page.dart';
import 'theme.dart';
import 'widgets.dart';

void openShow(BuildContext context, Show show) {
  if (show.isSingle) {
    playEpisode(context, show, show.episodes.first);
    return;
  }
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => ShowPage(show: show)));
}

class ShowPage extends StatefulWidget {
  const ShowPage({super.key, required this.show});
  final Show show;

  @override
  State<ShowPage> createState() => _ShowPageState();
}

class _ShowPageState extends State<ShowPage> {
  late int _season = store.resumeEpisode(widget.show).season;

  static String _seasonName(int s) => s == 0 ? 'Specials' : 'Season $s';

  Future<void> _pickSeason() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final s in widget.show.seasons)
              ListTile(
                title: Text(
                  _seasonName(s),
                  style: TextStyle(fontSize: 17, fontWeight: s == _season ? FontWeight.w700 : FontWeight.w500),
                ),
                trailing: s == _season ? const SoftIcon(iconCheck, filled: true) : null,
                onTap: () => Navigator.pop(context, s),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _season = picked);
  }

  @override
  Widget build(BuildContext context) {
    final show = widget.show;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 840;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final resume = store.playTarget(show);
          final finished = store.watchStateOf(show) == WatchState.finished;
          final p = store.progressOf(resume);
          final episodes = show.episodes.where((e) => e.season == _season).toList();
          final watched = show.episodes.where((e) => store.progressOf(e)?.watched ?? false).length;
          final facts = [
            show.category.label,
            if (show.seasons.where((s) => s > 0).length > 1) '${show.seasons.where((s) => s > 0).length} seasons',
            '${show.episodes.length} episodes',
            if (watched > 0) '$watched watched',
          ].join('  •  ');
          final button = WatchButton(
            icon: finished ? iconRewatch : iconPlay,
            label: finished
                ? 'Rewatch'
                : p != null && p.inProgress
                ? 'Resume ${episodeLabel(show, resume)}'
                : 'Play ${episodeLabel(show, resume)}',
            onPressed: () => playEpisode(context, show, resume),
          );
          final progress = p != null && p.inProgress
              ? Row(
                  children: [
                    Expanded(child: ProgressLine(p.fraction)),
                    const SizedBox(width: Space.md),
                    Text(timeLeft(p), style: text.bodySmall),
                  ],
                )
              : null;
          final title = Text(show.title, style: text.headlineMedium?.copyWith(fontSize: wide ? 52 : 28, height: 1.05));
          final meta = Text(
            facts,
            style: TextStyle(fontSize: wide ? 15 : 13, color: context.c.muted),
          );
          final season = show.seasons.length > 1
              ? FilledButton.icon(
                  onPressed: _pickSeason,
                  style: FilledButton.styleFrom(
                    backgroundColor: context.c.raised,
                    foregroundColor: context.c.text,
                    padding: const EdgeInsets.only(left: Space.lg, right: Space.md),
                  ),
                  iconAlignment: IconAlignment.end,
                  icon: const SoftIcon(iconExpand),
                  label: Text(_seasonName(_season)),
                )
              : Text('Episodes', style: text.titleLarge);
          final top = MediaQuery.paddingOf(context).top;
          final side = wide ? 48.0 : Space.lg;

          return Stack(
            children: [
              ListView(
                padding: EdgeInsets.zero,
                children: [
                  SizedBox(
                    height: wide ? (size.height * 0.58).clamp(360.0, 600.0) : size.width * 0.72 + top,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (wide)
                          Backdrop(show: show, store: store)
                        else ...[
                          Cover(show: show, store: store, landscape: true, showTitle: false, cacheWidth: 1000),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.4, 1],
                                colors: [context.c.background.withValues(alpha: 0), context.c.background],
                              ),
                            ),
                          ),
                        ],
                        if (wide)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(48, 72, 48, Space.xl),
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 520),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    title,
                                    const SizedBox(height: Space.md),
                                    meta,
                                    if (progress != null) ...[
                                      const SizedBox(height: Space.lg),
                                      SizedBox(width: 360, child: progress),
                                    ],
                                    const SizedBox(height: Space.lg),
                                    button,
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!wide)
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: side),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          title,
                          const SizedBox(height: Space.sm),
                          meta,
                          const SizedBox(height: Space.lg),
                          button,
                          if (progress != null) ...[const SizedBox(height: Space.md), progress],
                        ],
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, Space.xl, side, Space.md),
                    child: Align(alignment: Alignment.centerLeft, child: season),
                  ),
                  for (final e in episodes)
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: side - Space.sm),
                      child: EpisodeTile(show: show, episode: e, current: e == resume, wide: wide),
                    ),
                  SizedBox(height: Space.xxl + MediaQuery.paddingOf(context).bottom),
                ],
              ),
              Positioned(
                top: top + Space.sm,
                left: side - Space.sm,
                child: RoundButton(
                  iconBack,
                  'Back',
                  () => Navigator.of(context).pop(),
                  background: context.c.background.withValues(alpha: 0.6),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class EpisodeTile extends StatelessWidget {
  const EpisodeTile({
    super.key,
    required this.show,
    required this.episode,
    this.current = false,
    this.wide = false,
    this.onTap,
  });

  final Show show;
  final Episode episode;
  final bool current;
  final bool wide;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = store.progressOf(episode);
    final watched = p?.watched ?? false;
    final text = Theme.of(context).textTheme;
    final meta = <String>[
      if (p != null && p.inProgress)
        timeLeft(p)
      else if (p != null && p.duration > Duration.zero)
        '${p.duration.inMinutes} min',
      if (episode.subtitles.isNotEmpty) 'CC',
    ].join(' · ');
    final number = episode.number == null ? '' : '${episode.number}. ';
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xs),
      child: Material(
        color: current ? context.c.raised : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.card),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.card),
          onTap: onTap ?? () => playEpisode(context, show, episode),
          onLongPress: () => store.setWatched(episode, !watched),
          child: Padding(
            padding: const EdgeInsets.all(Space.sm),
            child: Row(
              children: [
                SizedBox(
                  width: wide ? 200 : 130,
                  child: Column(
                    children: [
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Cover(show: show, store: store, landscape: true, showTitle: false),
                            Center(
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: const Color(0x80000000),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 1.2),
                                ),
                                child: const SoftIcon(iconPlay, filled: true, size: 22, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (p != null && p.inProgress) ...[const SizedBox(height: 4), ProgressLine(p.fraction)],
                    ],
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$number${episode.title}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: wide ? 16 : 14, fontWeight: FontWeight.w700),
                      ),
                      if (meta.isNotEmpty) ...[const SizedBox(height: 3), Text(meta, style: text.bodySmall)],
                    ],
                  ),
                ),
                Tooltip(
                  message: watched ? 'Watched. Hold to mark unwatched' : 'Hold to mark watched',
                  child: SoftIcon(iconCheck, filled: watched, color: watched ? context.c.accentText : context.c.track),
                ),
                const SizedBox(width: Space.sm),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
