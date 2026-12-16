import 'package:wakelock_plus/wakelock_plus.dart';

/// Keeps the screen on while a player is open.
///
/// When the next episode replaces the player, the new page opens before the old
/// one closes. Each call names its [owner], so the old page cannot let the
/// screen lock while the new one is playing.
class ScreenAwake {
  static Object? _owner;

  static void hold(Object owner) {
    _owner = owner;
    WakelockPlus.enable().ignore();
  }

  /// Asks again, in case the system dropped the request during a long video.
  static void renew(Object owner) {
    if (_owner == owner) WakelockPlus.enable().ignore();
  }

  static void release(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    WakelockPlus.disable().ignore();
  }
}
