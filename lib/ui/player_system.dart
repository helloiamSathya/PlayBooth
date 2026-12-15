import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Android extras for the open player: picture-in-picture, and the media
/// controls on the lock screen and in the notification shade.
///
/// When the next episode replaces the player, the new page takes over before
/// the old one is disposed, so each call names its [owner] and the old page
/// cannot switch off what the new one has just switched on.
class PlayerSystem {
  static const _channel = MethodChannel('playbooth/player');
  static Object? _owner;
  static void Function(String command, int? arg)? _onCommand;
  static void Function(bool on, bool closed)? _onPip;
  static bool _askedNotifications = false;

  static bool get supported => Platform.isAndroid;

  static void attach(
    Object owner, {
    required void Function(String command, int? arg) onCommand,
    required void Function(bool on, bool closed) onPip,
  }) {
    if (!supported) return;
    _owner = owner;
    if (!_askedNotifications) {
      // Android 13+ hides the lock-screen controls of an app that may not post notifications.
      _askedNotifications = true;
      Permission.notification.request();
    }
    _onCommand = onCommand;
    _onPip = onPip;
    _channel.setMethodCallHandler((call) async {
      final args = (call.arguments as Map?) ?? const {};
      switch (call.method) {
        case 'command':
          _onCommand?.call(args['command'] as String, (args['arg'] as num?)?.toInt());
        case 'pip':
          _onPip?.call(args['on'] == true, args['closed'] == true);
      }
    });
  }

  static Future<void> detach(Object owner) async {
    if (!supported || _owner != owner) return;
    _owner = null;
    _onCommand = null;
    _onPip = null;
    await _call('setPip', {'enabled': false});
    await _call('end');
  }

  static Future<void> setPip(Object owner, {required bool enabled, int width = 16, int height = 9}) async {
    if (supported && _owner == owner) await _call('setPip', {'enabled': enabled, 'width': width, 'height': height});
  }

  static Future<void> update(
    Object owner, {
    required String title,
    required String subtitle,
    String? poster,
    required bool playing,
    required Duration position,
    required Duration duration,
    required double speed,
  }) async {
    if (!supported || _owner != owner) return;
    await _call('update', {
      'title': title,
      'subtitle': subtitle,
      'poster': poster,
      'playing': playing,
      'position': position.inMilliseconds,
      'duration': duration.inMilliseconds,
      'speed': speed,
    });
  }

  static Future<void> _call(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on PlatformException {
      // Picture-in-picture or the notification may be unavailable; playback goes on without them.
    } on MissingPluginException {
      // Not on a device with the native side, e.g. tests.
    }
  }
}
