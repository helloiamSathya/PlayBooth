import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/legacy.dart';

import 'core/frames.dart';
import 'core/models.dart';
import 'core/store.dart';
import 'core/sync.dart';
import 'ui/home_page.dart';
import 'ui/library_page.dart';
import 'ui/player_page.dart';
import 'ui/search_page.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

late final AppStore store;
late final SyncService sync;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) {
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        title: 'PlayBooth',
        minimumSize: Size(420, 640),
        size: Size(1280, 820),
        center: true,
        backgroundColor: AppColors.brandNavy,
      ),
      () async => windowManager.show(),
    );
  }
  store = AppStore();
  await store.load();
  sync = SyncService(store);
  await sync.start();
  FrameGrabber(store);
  runApp(const PlayBoothApp());
}

class PlayBoothApp extends StatelessWidget {
  const PlayBoothApp({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => MaterialApp(
      title: 'PlayBooth',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (store.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      home: const Shell(),
    ),
  );
}

/// Bottom bar on phones, a menu across the top on wide windows.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // For testing: PLAYBOOTH_TEST_FILE=<video> opens it straight away.
    final testFile = Platform.environment['PLAYBOOTH_TEST_FILE'];
    if (testFile != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ep = Episode(path: testFile, key: 'debug/test', title: 'Test', season: 1, number: 1);
        playEpisode(context, Show(id: 'debug', category: Category.videos, title: 'Test', episodes: [ep]), ep);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      store.saveNow();
    } else if (state == AppLifecycleState.resumed) {
      sync.syncAll();
    }
  }

  static const _items = [(iconHome, 'Home'), (iconSearch, 'Search'), (iconLibrary, 'Library')];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final body = IndexedStack(
      index: _tab,
      children: [
        // Home runs its artwork under the status bar and the top menu; the others start below them.
        HomePage(onOpenLibrary: () => pickLibraryFolder(context)),
        for (final page in const [SearchPage(), LibraryPage()])
          SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.only(top: wide ? 64 : 0),
              child: page,
            ),
          ),
      ],
    );
    if (!wide) {
      return Scaffold(
        body: body,
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            for (final (icon, label) in _items)
              NavigationDestination(
                icon: SoftIcon(icon, color: context.c.muted),
                selectedIcon: SoftIcon(icon, filled: true, color: context.c.text),
                label: label,
              ),
          ],
        ),
      );
    }
    return Scaffold(
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.axis == Axis.vertical && n.depth == 0) {
                final down = n.metrics.pixels > 40;
                if (down != _scrolled) setState(() => _scrolled = down);
              }
              return false;
            },
            child: body,
          ),
          _TopMenu(tab: _tab, solid: _scrolled || _tab != 0, onTab: (i) => setState(() => _tab = i)),
        ],
      ),
    );
  }
}

/// Logo, the home categories, search and library. Clear over the home banner, solid once scrolled.
class _TopMenu extends StatelessWidget {
  const _TopMenu({required this.tab, required this.solid, required this.onTab});
  final int tab;
  final bool solid;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([homeFilter, store]),
    builder: (context, _) {
      Widget link(String label, bool on, VoidCallback onTap) => Semantics(
        selected: on,
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            foregroundColor: on ? context.c.text : context.c.muted,
            padding: const EdgeInsets.symmetric(horizontal: Space.md),
          ),
          child: Text(label, style: TextStyle(fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
        ),
      );
      void home(Category? c) {
        homeFilter.value = c;
        onTab(0);
      }

      return AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 48),
        color: context.c.background.withValues(alpha: solid ? 0.97 : 0),
        child: Row(
          children: [
            const Wordmark(size: 32),
            const SizedBox(width: Space.xl),
            link('Home', tab == 0 && homeFilter.value == null, () => home(null)),
            for (final c in Category.values)
              if (store.byCategory(c).isNotEmpty) link(c.label, tab == 0 && homeFilter.value == c, () => home(c)),
            const Spacer(),
            if (store.scanning)
              const Padding(
                padding: EdgeInsets.only(right: Space.md),
                child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            RoundButton(iconSearch, 'Search', () => onTab(1), filled: tab == 1),
            RoundButton(iconLibrary, 'Library and settings', () => onTab(2), filled: tab == 2),
          ],
        ),
      );
    },
  );
}
