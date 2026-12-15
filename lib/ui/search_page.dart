import 'package:flutter/material.dart';

import '../core/models.dart';
import '../main.dart';
import 'show_page.dart';
import 'theme.dart';
import 'widgets.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shows = q.isEmpty ? const <Show>[] : store.shows.where((s) => s.title.toLowerCase().contains(q)).toList();
    final episodes = q.isEmpty
        ? const <(Show, Episode)>[]
        : [
            for (final s in store.shows)
              for (final e in s.episodes)
                if (e.title.toLowerCase().contains(q) && !s.title.toLowerCase().contains(q)) (s, e),
          ].take(60).toList();
    final text = Theme.of(context).textTheme;
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final side = wide ? 48.0 : Space.lg;
    // Before typing, every title is there to browse.
    final grid = q.isEmpty ? store.shows : shows;
    Widget heading(String label) => SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(side, Space.lg, side, Space.md),
        child: Text(label, style: text.titleLarge),
      ),
    );
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(side, Space.lg, side, Space.sm),
            child: TextField(
              autofocus: false,
              onChanged: (v) => setState(() => _query = v),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
              decoration: InputDecoration(
                hintText: 'Search series, anime, movies, episodes',
                hintStyle: TextStyle(color: context.c.muted),
                prefixIcon: SoftIcon(iconSearch, color: context.c.muted),
                filled: true,
                fillColor: context.c.raised,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Radii.card),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        ),
        if (q.isNotEmpty && shows.isEmpty && episodes.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(side),
              child: Text('Nothing matches “$_query”.', style: text.bodyMedium?.copyWith(color: context.c.muted)),
            ),
          ),
        if (grid.isNotEmpty) ...[
          heading(q.isEmpty ? 'All titles' : 'Titles'),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: wide ? 180 : 130,
                mainAxisSpacing: Space.sm,
                crossAxisSpacing: Space.sm,
                childAspectRatio: 1 / 1.45,
              ),
              itemCount: grid.length,
              itemBuilder: (context, i) => PosterTile(
                show: grid[i],
                store: store,
                subtitle: grid[i].category.label,
                onTap: () => openShow(context, grid[i]),
              ),
            ),
          ),
        ],
        if (episodes.isNotEmpty) ...[
          heading('Episodes'),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side - Space.sm),
            sliver: SliverList.list(
              children: [for (final (s, e) in episodes) EpisodeTile(show: s, episode: e)],
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: Space.xxl)),
      ],
    );
  }
}
