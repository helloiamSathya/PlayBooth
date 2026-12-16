import 'dart:io';

import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playbooth/core/models.dart';
import 'package:playbooth/core/store.dart';
import 'package:playbooth/main.dart';
import 'package:playbooth/ui/player_page.dart';
import 'package:vlc_player/vlc_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';

void main() {
  setUpAll(() => store = AppStore()..dataDir = Directory.systemTemp.createTempSync('pb'));

  testWidgets('the screen stays on when the next episode starts, until the player closes', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('window_manager'), (_) async => null);
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async => null);
    bool? awake;
    wakelockPlusPlatformInstance = _FakeWakelock((on) => awake = on);
    final episodes = [
      for (var i = 1; i < 3; i++) Episode(path: 'x$i', key: 'x$i', title: 'Episode $i', season: 1, number: i),
    ];
    final show = Show(id: 's', category: Category.series, title: 'Show', episodes: episodes);
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    final home = t.element(find.byType(Scaffold));
    playEpisode(home, show, episodes[0]);
    await settle();
    expect(awake, isTrue);

    playEpisode(t.element(find.byType(VlcPlayer)), show, episodes[1], replace: true);
    await settle();
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(awake, isTrue);

    Navigator.of(home).pop();
    await settle();
    expect(find.byType(PlayerPage), findsNothing);
    expect(awake, isFalse);
    await t.pump(const Duration(seconds: 15));
  });

  testWidgets('a second tap hides the controls; pulling down fills the upright screen', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(t.view.reset);
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('window_manager'), (_) async => null);
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async => null);
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
    final episodes = [
      for (var i = 1; i < 4; i++) Episode(path: 'x$i', key: 'x$i', title: 'Episode $i', season: 1, number: i),
    ];
    final show = Show(id: 's', category: Category.series, title: 'Show', episodes: episodes);

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 780);
    await t.pumpWidget(
      MaterialApp(
        home: PlayerPage(show: show, episode: episodes.first),
      ),
    );
    final video = find.byType(VlcPlayer);
    t.widget<VlcPlayer>(video).controller.value = const VlcPlayerValue().copyWith(
      isReady: true,
      state: VlcPlaybackState.playing,
      position: const Duration(minutes: 16),
      duration: const Duration(minutes: 44),
    );
    await settle();

    double controls() => t.widget<AnimatedOpacity>(find.byType(AnimatedOpacity).last).opacity;
    Future<void> tapVideo() async {
      await t.tapAt(const Offset(50, 70));
      await settle();
    }

    if (controls() == 0) await tapVideo();
    expect(controls(), 1);
    await tapVideo();
    expect(controls(), 0);
    await tapVideo();
    expect(controls(), 1);

    // The drag starts on the pause button: it must still move the video.
    final small = t.getSize(video).height;
    await t.dragFrom(const Offset(180, 95), const Offset(0, 300));
    await settle();
    expect(t.getSize(video).height, 780);
    await t.dragFrom(const Offset(180, 600), const Offset(0, -300));
    await settle();
    expect(t.getSize(video).height, small);

    // Sideways nothing runs off the edge.
    t.view.physicalSize = const Size(740, 360);
    // While turning, one layout pass mixes the old and new sizes; it is never drawn.
    await t.pump();
    t.takeException();
    await settle();
    expect(t.getSize(video), const Size(740, 360));

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 15));
    debugDefaultTargetPlatformOverride = null;
  });
}

class _FakeWakelock extends WakelockPlusPlatformInterface {
  _FakeWakelock(this.onToggle);
  final void Function(bool on) onToggle;

  @override
  bool get isMock => true;

  @override
  Future<void> toggle({required bool enable}) async => onToggle(enable);

  @override
  Future<bool> get enabled async => false;
}
