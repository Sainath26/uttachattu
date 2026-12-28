import 'dart:async';

import 'package:flutter/services.dart';

/// Every touch signal in the app, one name for each moment, so that the feel
/// can be changed here alone.
///
/// Two rules. A signal never depends on what is in the food, because that
/// would rate it. And it only repeats what the screen already shows, because
/// a phone may have vibration turned off. Android applies that setting.
abstract final class Haptics {
  static const _host = MethodChannel('uttachathu/host');

  /// Time for the tick to end, so that the recording does not pick it up.
  static const settle = Duration(milliseconds: 60);

  /// Android before 11 has no "done" or "error" signal.
  static bool _older = false;

  static Future<void> prepare() async {
    try {
      final version = await _host.invokeMethod<int>('androidVersion');
      _older = version != null && version < 30;
    } catch (_) {
      _older = false;
    }
  }

  /// The camera has the picture, so the pack can move again.
  static void photoTaken() => _play(HapticFeedback.heavyImpact);

  static void resultReady() => _done();
  static void answerReady() => _done();

  /// A photo, scan or question did not work.
  static void failed() =>
      _play(_older ? HapticFeedback.vibrate : HapticFeedback.errorNotification);

  static void listening() => _play(HapticFeedback.selectionClick);
  static void questionSent() => _play(HapticFeedback.lightImpact);

  /// The recording was dropped and nothing was sent.
  static void cancelled() => _play(HapticFeedback.mediumImpact);

  static void choice() => _play(HapticFeedback.selectionClick);

  static void _done() => _play(
    _older ? HapticFeedback.heavyImpact : HapticFeedback.successNotification,
  );

  static void _play(Future<void> Function() signal) => unawaited(
    signal().catchError((Object _) {
      // A missing signal must never stop the app.
    }),
  );
}
