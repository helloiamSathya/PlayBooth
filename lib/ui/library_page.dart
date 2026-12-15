import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../main.dart';
import 'theme.dart';
import 'widgets.dart';

/// Asks for "All files access" on Android, then for a folder, and adds it.
Future<void> pickLibraryFolder(BuildContext context) async {
  if (Platform.isAndroid) {
    // Reading folders by path on Android 11+ needs "All files access".
    final status = await Permission.manageExternalStorage.request();
    if (!status.isGranted) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('PlayBooth needs “All files access” to read your video folders.'),
          action: SnackBarAction(label: 'Open settings', onPressed: openAppSettings),
        ),
      );
      return;
    }
  }
  final path = await FilePicker.getDirectoryPath(dialogTitle: 'Choose your media folder');
  if (path != null) await store.addRoot(path);
}

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  @override
  void initState() {
    super.initState();
    sync.onChanged = () {
      if (mounted) setState(() {});
    };
  }

  Future<void> _addFolder() => pickLibraryFolder(context);

  Future<void> _addDevice() async {
    final controller = TextEditingController();
    final address = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add a device by address'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: 'IP address, e.g. 192.168.1.20'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Sync')),
        ],
      ),
    );
    if (address == null || address.isEmpty) return;
    final ok = await sync.syncWith(address);
    if (ok) store.update(() => store.peers.putIfAbsent(address, () => address));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? 'Synced.' : 'Could not reach $address. Check the code and that both are on the same Wi-Fi.'),
      ),
    );
  }

  Future<void> _editCode() async {
    final controller = TextEditingController(text: store.syncCode);
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sync code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Type the same code on your phone and your PC.'),
            const SizedBox(height: Space.md),
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 6,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '6 digits'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (code != null && RegExp(r'^\d{6}$').hasMatch(code)) {
      store.update(() => store.syncCode = code);
      sync.syncAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: text.titleMedium),
          const SizedBox(height: Space.sm),
          ...children,
        ],
      ),
    );
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final count = store.shows.fold<int>(0, (n, s) => n + s.episodes.length);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(Space.xl),
              children: [
                Text('Library', style: text.headlineSmall),
                if (store.scanning)
                  Container(
                    margin: const EdgeInsets.only(top: Space.lg),
                    padding: const EdgeInsets.all(Space.lg),
                    decoration: BoxDecoration(color: context.c.raised, borderRadius: BorderRadius.circular(Radii.card)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Scanning your folders…', style: TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: Space.sm),
                        const LinearProgressIndicator(minHeight: 4),
                        const SizedBox(height: Space.sm),
                        Text(
                          'You can keep watching while this runs.',
                          style: TextStyle(fontSize: 12, color: context.c.muted),
                        ),
                      ],
                    ),
                  ),
                section('Folders', [
                  for (final root in store.roots)
                    Card(
                      color: context.c.surface,
                      margin: const EdgeInsets.only(bottom: Space.sm),
                      child: ListTile(
                        leading: const SoftIcon(iconFolder),
                        title: Text(root, maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing: RoundButton(iconDelete, 'Remove folder', () => store.removeRoot(root)),
                      ),
                    ),
                  if (store.roots.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.sm),
                      child: Text('${store.shows.length} titles · $count videos', style: text.bodySmall),
                    ),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      FilledButton.icon(
                        onPressed: _addFolder,
                        icon: SoftIcon(iconAdd, color: context.c.onAccent),
                        label: const Text('Add folder'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: store.scanning || store.roots.isEmpty ? null : store.rescan,
                        icon: const SoftIcon(iconRefresh),
                        label: const Text('Rescan now'),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    'Inside your folder, keep Series, Anime, Movies and Videos folders. Each title is its own folder.',
                    style: text.bodySmall?.copyWith(height: 1.5),
                  ),
                ]),
                section('Appearance', [
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'system', label: Text('System')),
                      ButtonSegment(value: 'light', label: Text('Light')),
                      ButtonSegment(value: 'dark', label: Text('Dark')),
                    ],
                    selected: {store.themeMode},
                    onSelectionChanged: (v) => store.update(() => store.themeMode = v.first),
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    'System follows your phone or Windows setting. The player stays dark.',
                    style: text.bodySmall?.copyWith(height: 1.5),
                  ),
                ]),
                section('Playback', [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Play next episode automatically'),
                    subtitle: const Text('Counts down 10 seconds first'),
                    value: store.autoNext,
                    onChanged: (v) => store.update(() => store.autoNext = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const SoftIcon(iconNight),
                    title: const Text('Night audio'),
                    subtitle: const Text('Quieter explosions, clearer voices'),
                    value: store.nightAudio,
                    onChanged: (v) => store.update(() => store.nightAudio = v),
                  ),
                ]),
                section('Sync between devices', [
                  Text(
                    'Watch progress syncs over your home Wi-Fi. Videos are not copied.',
                    style: text.bodySmall?.copyWith(height: 1.5),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const SoftIcon(iconSync),
                    title: Text('Sync code ${store.syncCode}'),
                    subtitle: const Text('Use the same code on every device'),
                    trailing: TextButton(onPressed: _editCode, child: const Text('Change')),
                  ),
                  for (final e in store.peers.entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(e.value),
                      subtitle: Text(e.key),
                      trailing: RoundButton(
                        iconClose,
                        'Forget device',
                        () => store.update(() => store.peers.remove(e.key)),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.sm),
                    child: Text(sync.status, style: text.bodySmall),
                  ),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          await sync.syncAll();
                          if (mounted) setState(() {});
                        },
                        icon: const SoftIcon(iconSync),
                        label: const Text('Sync now'),
                      ),
                      TextButton(onPressed: _addDevice, child: const Text('Add device by address')),
                    ],
                  ),
                ]),
                if (Platform.isWindows)
                  section('Keyboard', [
                    Text(
                      'Space  play or pause\n← →  skip 10 s\n↑ ↓  volume\nF  full screen\nN  next episode',
                      style: text.bodySmall?.copyWith(height: 1.8),
                    ),
                  ]),
                const SizedBox(height: Space.xxl),
              ],
            ),
          ),
        );
      },
    );
  }
}
