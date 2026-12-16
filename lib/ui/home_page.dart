import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/store.dart';
import '../main.dart';
import 'player_page.dart';
import 'show_page.dart';
import 'theme.dart';
import 'widgets.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.onOpenLibrary});
  final VoidCallback onOpenLibrary;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      if (store.roots.isEmpty) return SafeArea(child: FirstRun(onChoose: onOpenLibrary));
      if (store.shows.isEmpty) {
        return Center(
          child: store.scanning
              ? const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: Space.lg),
                    Text('Reading your folders…'),
                  ],
                )
              : const Padding(
                  padding: EdgeInsets.all(Space.xl),
                  child: Text(
                    'No videos found. Check that your folder has Series, Anime, Movies or Videos inside it.',
                    textAlign: TextAlign.center,
                  ),
                ),
        );
      }
      return _Home();
    },
  );
}

/// The category the home screen is narrowed to, or null for everything.
final homeFilter = ValueNotifier<Category?>(null);

String showCount(Show s) {
  if (s.isSingle) return s.category == Category.movies ? 'Movie' : 'Video';
  final n = s.seasons.where((x) => x > 0).length;
  return n > 1
      ? '$n seasons'
      : '${s.episodes.length} ${s.category == Category.movies || s.category == Category.videos ? 'videos' : 'episodes'}';
}

class _Home extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: homeFilter,
    builder: (context, filter, _) {
      final width = MediaQuery.sizeOf(context).width;
      final wide = width >= 840;
      final inset = wide ? 48.0 : Space.lg;
      final posterW = wide ? 160.0 : 112.0;
      bool shown(Show s) => filter == null || s.category == filter;
      final cont = store.continueWatching().where((x) => shown(x.$1)).toList();
      final titles = store.shows.where(shown).toList();

      Widget gap(double h) => SliverToBoxAdapter(child: SizedBox(height: h));
      return Stack(
        children: [
          if (!wide)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 520,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x592163F7), Color(0x002163F7)],
                  ),
                ),
              ),
            ),
          CustomScrollView(
            slivers: [
              if (!wide) SliverToBoxAdapter(child: _PhoneHeader(filter: filter)),
              if (titles.isNotEmpty)
                SliverToBoxAdapter(
                  child: _Slideshow(key: ValueKey(filter), titles: titles, wide: wide),
                ),
              if (titles.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, 120, inset, 0),
                    child: Text('Nothing in ${filter!.label} yet.', textAlign: TextAlign.center),
                  ),
                ),
              if (cont.isNotEmpty) ...[
                gap(Space.xl),
                SliverToBoxAdapter(
                  child: Shelf(
                    title: 'Continue watching',
                    inset: inset,
                    height: wide ? 260 * 9 / 16 + 52 : posterW * 1.45 + 40,
                    children: [
                      for (final (s, e) in cont)
                        SizedBox(
                          width: wide ? 260 : posterW,
                          child: _ContinueCard(show: s, episode: e, wide: wide),
                        ),
                    ],
                  ),
                ),
              ],
              if (filter == null)
                for (final c in Category.values)
                  if (store.byCategory(c).isNotEmpty) ...[
                    gap(Space.xl),
                    SliverToBoxAdapter(
                      child: Shelf(
                        title: c.label,
                        inset: inset,
                        height: posterW * 1.45,
                        children: [
                          for (final s in store.byCategory(c))
                            SizedBox(
                              width: posterW,
                              child: PosterTile(
                                show: s,
                                store: store,
                                subtitle: showCount(s),
                                onTap: () => openShow(context, s),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
              if (filter != null && titles.isNotEmpty) ...[
                gap(Space.xl),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  sliver: SliverToBoxAdapter(
                    child: Text('All ${filter.label.toLowerCase()}', style: Theme.of(context).textTheme.titleMedium),
                  ),
                ),
                gap(Space.md),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  sliver: SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: wide ? 180 : 130,
                      mainAxisSpacing: Space.sm,
                      crossAxisSpacing: Space.sm,
                      childAspectRatio: 1 / 1.45,
                    ),
                    itemCount: titles.length,
                    itemBuilder: (context, i) => PosterTile(
                      show: titles[i],
                      store: store,
                      subtitle: showCount(titles[i]),
                      onTap: () => openShow(context, titles[i]),
                    ),
                  ),
                ),
              ],
              gap(Space.xxl),
            ],
          ),
        ],
      );
    },
  );
}

/// Logo and the category chips. Choosing a chip narrows the page; the cross clears it.
class _PhoneHeader extends StatelessWidget {
  const _PhoneHeader({required this.filter});
  final Category? filter;

  @override
  Widget build(BuildContext context) {
    Widget chip(Widget child, VoidCallback onTap, {bool on = false, String? label}) => Padding(
      padding: const EdgeInsets.only(right: Space.sm),
      child: Semantics(
        button: true,
        selected: on,
        label: label,
        child: Material(
          color: on ? context.c.raised : Colors.transparent,
          shape: StadiumBorder(side: BorderSide(color: context.c.outline)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9), child: child),
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            child: Row(
              children: [
                const Wordmark(size: 34),
                const Spacer(),
                if (store.scanning)
                  const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
          ),
          ScrollConfiguration(
            behavior: const DragScroll(),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.sm, Space.lg),
              child: Row(
                children: [
                  if (filter != null)
                    chip(const SoftIcon(iconClose, size: 18), () => homeFilter.value = null, label: 'Show everything'),
                  for (final c in Category.values)
                    if ((filter == null || filter == c) && store.byCategory(c).isNotEmpty)
                      chip(
                        Text(c.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        () => homeFilter.value = c,
                        on: filter == c,
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _watchLabel(Show show, Episode e, {bool long = false}) {
  final p = store.progressOf(e);
  return switch (store.watchStateOf(show)) {
    WatchState.fresh => 'Play',
    WatchState.finished => 'Rewatch',
    WatchState.watching when !long => 'Resume',
    // Between two episodes there is no time to resume from.
    WatchState.watching =>
      p != null && p.inProgress ? 'Resume from ${formatTime(p.position)}' : 'Resume ${episodeLabel(show, e)}',
  };
}

IconData _watchIcon(Show show) => store.watchStateOf(show) == WatchState.finished ? iconRewatch : iconPlay;

final _mix = Random().nextInt(1 << 30);

/// The titles of one round of the slideshow: what is being watched, most recent first, then everything not
/// started, in an order that changes each time the app opens. Finished titles come up less: one for every five
/// others, the next ones each round.
List<Show> slideshowTitles(AppStore store, List<Show> titles, int round) {
  List<Show> of(WatchState state) => titles.where((s) => store.watchStateOf(s) == state).toList();
  final recent = [for (final (s, _) in store.continueWatching()) s];
  final watching = of(WatchState.watching)..sort((a, b) => recent.indexOf(a).compareTo(recent.indexOf(b)));
  final fresh = of(WatchState.fresh)..sort((a, b) => Object.hash(_mix, a.id).compareTo(Object.hash(_mix, b.id)));
  final finished = of(WatchState.finished);
  final others = [...watching, ...fresh];
  if (others.isEmpty || finished.isEmpty) return [...others, ...finished];
  final n = min(finished.length, max(1, others.length ~/ 5));
  return [...others, for (var i = 0; i < n; i++) finished[(round * n + i) % finished.length]];
}

String _leadLine(Show show, Episode e) {
  final p = store.progressOf(e);
  if (store.watchStateOf(show) == WatchState.finished) return '${showCount(show)}  •  Watched';
  return {subtitleOf(show, e), if (p != null && p.inProgress) timeLeft(p) else showCount(show)}.join('  •  ');
}

/// One title of the phone's slideshow. Every card is the same height, so the page below never jumps.
class _PhoneLead extends StatelessWidget {
  const _PhoneLead({super.key, required this.show, required this.episode, required this.aspect, required this.place});

  /// Shape of the artwork, the same for all cards.
  final double aspect;

  /// "2 of 37", or null for a library with one title.
  final String? place;
  final Show show;
  final Episode episode;

  @override
  Widget build(BuildContext context) {
    final p = store.progressOf(episode);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 36),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.panel),
          boxShadow: const [BoxShadow(color: Color(0x73000000), blurRadius: 28, offset: Offset(0, 10))],
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.panel),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ColoredBox(
          color: AppColors.brandNavy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The whole poster shows, so the title printed on it stays readable; the details sit below it.
              AspectRatio(
                aspectRatio: aspect,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      onTap: () => openShow(context, show),
                      child: Cover(show: show, store: store, showTitle: false, cacheWidth: 1000),
                    ),
                    const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.88, 1],
                            colors: [Color(0x0000041F), AppColors.brandNavy],
                          ),
                        ),
                      ),
                    ),
                    // A poster carries its own title.
                    if (show.poster == null)
                      IgnorePointer(
                        child: Container(
                          alignment: Alignment.bottomCenter,
                          padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xs),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: [0.55, 0.95],
                              colors: [Color(0x0000041F), AppColors.brandNavy],
                            ),
                          ),
                          child: Text(
                            show.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineMedium
                                ?.copyWith(fontSize: 32, color: Colors.white),
                          ),
                        ),
                      ),
                    if (place != null)
                      Positioned(
                        top: Space.md,
                        right: Space.md,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs),
                          decoration: BoxDecoration(
                            color: const Color(0x99000000),
                            borderRadius: BorderRadius.circular(Radii.pill),
                          ),
                          child: Text(
                            place!,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              // White on navy in both themes.
              Theme(
                data: buildTheme(Brightness.dark),
                child: Builder(
                  builder: (context) => Padding(
                    padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
                    child: Column(
                      children: [
                        const SizedBox(height: Space.xs),
                        Text(
                          _leadLine(show, episode),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                        const SizedBox(height: Space.md),
                        SizedBox(height: 4, child: p != null && p.inProgress ? ProgressLine(p.fraction) : null),
                        const SizedBox(height: Space.md),
                        Row(
                          children: [
                            Expanded(
                              child: WatchButton(
                                icon: _watchIcon(show),
                                label: _watchLabel(show, episode),
                                onPressed: () => playEpisode(context, show, episode),
                              ),
                            ),
                            if (!show.isSingle) ...[
                              const SizedBox(width: Space.sm),
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: () => openShow(context, show),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: context.c.raised,
                                    foregroundColor: context.c.text,
                                    padding: const EdgeInsets.symmetric(horizontal: Space.md),
                                  ),
                                  icon: const SoftIcon(iconLibrary, size: 22),
                                  label: const Text('Episodes'),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The home banner, moving through the library. It waits while a button is under the mouse, a finger is on it or
/// another page is on top, and moves by a sideways drag too, or on a wide screen by its arrows.
class _Slideshow extends StatefulWidget {
  const _Slideshow({super.key, required this.titles, required this.wide});
  final bool wide;
  final List<Show> titles;

  @override
  State<_Slideshow> createState() => _SlideshowState();
}

class _SlideshowState extends State<_Slideshow> {
  Timer? _timer;
  List<Show> _slides = const [];
  String? _id;
  int _round = 0;
  bool _hold = false;
  double _dragged = 0;

  /// The current title is kept by id: the order changes as videos are watched.
  int get _index => max(0, _slides.indexWhere((s) => s.id == _id));

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) {
      final away = const [
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ].contains(WidgetsBinding.instance.lifecycleState);
      if (_hold || away || ModalRoute.of(context)?.isCurrent == false || MediaQuery.disableAnimationsOf(context)) {
        return;
      }
      _go(1);
    });
  }

  void _go(int step) {
    if (_slides.length < 2) return;
    final next = _index + step;
    setState(() {
      if (next >= _slides.length) {
        _slides = slideshowTitles(store, widget.titles, ++_round);
      }
      _id = _slides[next % _slides.length].id;
      // A button that leaves the screen never reports the mouse leaving it.
      _hold = false;
    });
    _restart();
  }

  @override
  Widget build(BuildContext context) {
    _slides = slideshowTitles(store, widget.titles, _round);
    final i = _index, show = _slides[i];
    _id = show.id;
    if (_slides.length > 1) precacheBackdrop(context, _slides[(i + 1) % _slides.length], store, wide: widget.wide);
    final child = widget.wide ? _wide(i) : _phone(i);
    return GestureDetector(
      onHorizontalDragStart: (_) => _dragged = 0,
      onHorizontalDragUpdate: (d) => _dragged += d.primaryDelta ?? 0,
      onHorizontalDragEnd: (d) {
        // A quick flick, or a slow drag far enough.
        final v = d.primaryVelocity ?? 0;
        final way = v.abs() > 200 ? v : (_dragged.abs() > 60 ? _dragged : 0);
        if (way != 0) _go(way < 0 ? 1 : -1);
      },
      child: child,
    );
  }

  Widget _phone(int i) {
    final show = _slides[i];
    // Without any artwork there are only patterns to show, so the cards take less room.
    final art = widget.titles.any((s) => s.poster != null || store.frameOf(s) != null);
    return Listener(
      onPointerDown: (_) => _hold = true,
      onPointerUp: (_) => _hold = false,
      onPointerCancel: (_) => _hold = false,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 400),
        child: _PhoneLead(
          key: ValueKey(show.id),
          show: show,
          episode: store.playTarget(show),
          aspect: art ? 0.69 : 1.1,
          place: _slides.length > 1 ? '${i + 1} of ${_slides.length}' : null,
        ),
      ),
    );
  }

  Widget _wide(int i) {
    final show = _slides[i];
    return SizedBox(
      height: (MediaQuery.sizeOf(context).height * 0.68).clamp(400.0, 720.0),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
            child: _WideLead(
              key: ValueKey(show.id),
              show: show,
              episode: store.playTarget(show),
              onHover: (over) => _hold = over,
            ),
          ),
          if (_slides.length > 1)
            Positioned(
              right: 48,
              bottom: 40,
              child: MouseRegion(
                onEnter: (_) => _hold = true,
                onExit: (_) => _hold = false,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RoundButton(
                      iconLeft,
                      'Previous title',
                      () => _go(-1),
                      background: context.c.background.withValues(alpha: 0.6),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.md),
                      child: Text(
                        '${i + 1} of ${_slides.length}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                    RoundButton(
                      iconRight,
                      'Next title',
                      () => _go(1),
                      background: context.c.background.withValues(alpha: 0.6),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One title of the desktop banner.
class _WideLead extends StatelessWidget {
  const _WideLead({super.key, required this.show, required this.episode, required this.onHover});
  final ValueChanged<bool> onHover;
  final Show show;
  final Episode episode;

  @override
  Widget build(BuildContext context) {
    final p = store.progressOf(episode);
    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Backdrop(show: show, store: store),
          Padding(
            padding: const EdgeInsets.fromLTRB(48, 80, 48, 40),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      show.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontSize: 56, height: 1.02),
                    ),
                    const SizedBox(height: Space.md),
                    Text(_leadLine(show, episode), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    if (p != null && p.inProgress) ...[
                      const SizedBox(height: Space.lg),
                      SizedBox(width: 320, child: ProgressLine(p.fraction)),
                    ],
                    const SizedBox(height: Space.xl),
                    MouseRegion(
                      onEnter: (_) => onHover(true),
                      onExit: (_) => onHover(false),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          WatchButton(
                            icon: _watchIcon(show),
                            label: _watchLabel(show, episode, long: true),
                            onPressed: () => playEpisode(context, show, episode),
                          ),
                          if (!show.isSingle) ...[
                            const SizedBox(width: Space.md),
                            FilledButton.icon(
                              onPressed: () => openShow(context, show),
                              style: FilledButton.styleFrom(
                                backgroundColor: context.c.raised.withValues(alpha: 0.85),
                                foregroundColor: context.c.text,
                              ),
                              icon: const SoftIcon(iconLibrary),
                              label: const Text('Episodes'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.show, required this.episode, required this.wide});
  final Show show;
  final Episode episode;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final p = store.progressOf(episode);
    return HoverLift(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.card),
        child: ColoredBox(
          color: context.c.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Tap(
                  label: 'Continue ${show.title}',
                  onTap: () => playEpisode(context, show, episode),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Cover(show: show, store: store, landscape: wide),
                      Center(
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: const Color(0x80000000),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                          child: const SoftIcon(iconPlay, filled: true, size: 28, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ProgressLine(p?.inProgress == true ? p!.fraction : 0),
              SizedBox(
                height: 40,
                child: Row(
                  children: [
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: Text(
                        wide && p?.inProgress == true
                            ? '${subtitleOf(show, episode)}  •  ${timeLeft(p!)}'
                            : subtitleOf(show, episode),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (!show.isSingle) RoundButton(iconInfo, 'All episodes', () => openShow(context, show), size: 40),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class FirstRun extends StatelessWidget {
  const FirstRun({super.key, required this.onChoose});
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget step(int n, String title, String body) => Padding(
      padding: const EdgeInsets.only(bottom: Space.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: context.c.raised,
            child: Text(
              '$n',
              style: TextStyle(fontWeight: FontWeight.w600, color: context.c.text),
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                const SizedBox(height: 2),
                Text(body, style: text.bodySmall?.copyWith(fontSize: 13, height: 1.5)),
              ],
            ),
          ),
        ],
      ),
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(Space.xl),
          children: [
            const Align(alignment: Alignment.centerLeft, child: LogoMark(size: 72)),
            const SizedBox(height: Space.xl),
            Text('Your videos, sorted and remembered.', style: text.headlineMedium),
            const SizedBox(height: Space.md),
            Text('Pick your media folder. Everything stays on this device.', style: subheading(context, size: 17)),
            const SizedBox(height: Space.xl),
            step(1, 'Folders become shelves', 'Series, Anime, Movies and Videos, each title from its folder name.'),
            step(2, 'Captions attach themselves', 'A matching .srt next to a video is picked up.'),
            step(3, 'It remembers your place', 'Every video resumes where you stopped, on every device.'),
            const SizedBox(height: Space.md),
            FilledButton.icon(
              onPressed: onChoose,
              icon: SoftIcon(iconFolder, color: context.c.onAccent),
              label: const Text('Choose a folder'),
            ),
          ],
        ),
      ),
    );
  }
}
