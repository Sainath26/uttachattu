import 'dart:async';
import 'dart:math';

import 'package:flutter/animation.dart';
import 'package:flutter/services.dart';

/// One stretch of vibration: how long in milliseconds, and how strong from 0
/// (still) to 255.
typedef Beat = (int, int);

/// Every touch signal in the app, one name for each moment, so that the feel
/// can be changed here alone. A scan has its own patterns, which follow what
/// moves on screen. The rest are Android's own light signals.
///
/// Two rules. A signal never depends on what is in the food, because that
/// would rate it. And it only repeats what the screen already shows, because
/// a phone may have vibration turned off. Android applies that setting.
abstract final class Haptics {
  static const _host = MethodChannel('uttachathu/host');

  /// Time for the bump to end, so that the recording does not pick it up.
  static const settle = Duration(milliseconds: 60);

  /// How long the line takes to cross the photo once.
  static const pass = Duration(milliseconds: 1800);

  /// How the line moves, which decides when each row is felt.
  static const Curve passCurve = Curves.easeInOut;

  /// How long the result builds up before it lands.
  static const buildUp = Duration(milliseconds: 260);

  /// Android before 11 has no "done" or "error" signal.
  static bool _older = false;
  static String? _last;

  static Future<void> prepare() async {
    try {
      final version = await _host.invokeMethod<int>('androidVersion');
      _older = version != null && version < 30;
    } catch (_) {
      _older = false;
    }
  }

  /// The finger goes down on the camera button.
  static void pressed() =>
      _play('pressed', const [(16, 150)], HapticFeedback.selectionClick);

  /// The camera has the picture, so the pack can move again. Two parts, like a
  /// shutter opening and closing.
  static void photoTaken() => _play('photoTaken', const [
    (22, 255),
    (48, 0),
    (34, 210),
  ], HapticFeedback.heavyImpact);

  /// The line crosses the label once. Later passes are softer, as a slow scan
  /// would otherwise tire the hand.
  static void scanning(int count) =>
      _play('scanning', count < 5 ? _pass : _softPass, null);

  static final _pass = passBeats(1);
  static final _softPass = passBeats(.75);

  /// A click for each row that the line crosses, faster and stronger in the
  /// middle where it moves fastest, then a bump where it turns.
  static List<Beat> passBeats(double strength) {
    const rows = 16, click = 24, bump = 30;
    final beats = <Beat>[];
    var now = 0;
    void at(int start, int length, int power) {
      if (start < now) return;
      if (start > now) beats.add((start - now, 0));
      beats.add((length, (power * strength).round()));
      now = start + length;
    }

    final last = pass.inMilliseconds - 3 * bump;
    for (var row = 1; row < rows; row++) {
      final time = (_timeAt(row / rows) * pass.inMilliseconds).round();
      final middle = sin(pi * row / rows);
      if (time + click < last) at(time, click, (170 + 85 * middle).round());
    }
    // Two clicks close together, so that the turn stands out.
    at(last, bump, 255);
    at(last + 2 * bump, bump, 255);
    return beats;
  }

  /// When the line reaches [place], both from 0 to 1.
  static double _timeAt(double place) {
    var low = 0.0, high = 1.0;
    for (var i = 0; i < 20; i++) {
      final middle = (low + high) / 2;
      passCurve.transform(middle) < place ? low = middle : high = middle;
    }
    return low;
  }

  /// Ends the clicks when the line goes. Leaves any newer signal alone.
  static void stopScanning() {
    if (_last != 'scanning') return;
    _last = null;
    unawaited(_host.invokeMethod<void>('stopVibration').catchError((_) {}));
  }

  /// Builds up, then lands as the main number does.
  static void resultReady() => _play('resultReady', const [
    (45, 40),
    (45, 70),
    (45, 105),
    (45, 145),
    (45, 190),
    (35, 0),
    (48, 255),
    (80, 0),
    (22, 150),
  ], _success);

  /// The label has been read: two quick clicks, like a buckle closing.
  static void labelRead() => _play('labelRead', const [
    (14, 170),
    (38, 0),
    (24, 255),
  ], HapticFeedback.mediumImpact);

  /// A photo or scan did not work: heavy, and fading away.
  static void scanFailed() => _play('scanFailed', const [
    (65, 255),
    (75, 0),
    (65, 220),
    (75, 0),
    (110, 130),
  ], _failure);

  // Everything outside a scan stays a light signal of Android's own.

  static void answerReady() => _spare(_success);

  /// A question or sharing did not work.
  static void failed() => _spare(_failure);

  static void listening() => _spare(HapticFeedback.selectionClick);
  static void questionSent() => _spare(HapticFeedback.lightImpact);

  /// The recording was dropped and nothing was sent.
  static void cancelled() => _spare(HapticFeedback.mediumImpact);

  static void choice() => _spare(HapticFeedback.selectionClick);

  // The ruler. A step, every tenth, and the ends and the half.

  static void notch() => _step('notch', 120, 22);
  static void notchMajor() => _step('notchMajor', 200, 22);
  static void notchEnd() => _step('notchEnd', 255, 0);

  static DateTime _stepped = DateTime(0);

  /// Clicks closer together than [rest] would blur into a buzz.
  static void _step(String name, int strength, int rest) {
    final now = DateTime.now();
    if (now.difference(_stepped).inMilliseconds < rest) return;
    _stepped = now;
    _play(name, [(20, strength)], HapticFeedback.selectionClick);
  }

  static Future<void> Function() get _success =>
      _older ? HapticFeedback.heavyImpact : HapticFeedback.successNotification;
  static Future<void> Function() get _failure =>
      _older ? HapticFeedback.vibrate : HapticFeedback.errorNotification;

  /// Plays [beats]. Where the phone cannot, Android's own [spare] signal is
  /// used. A missing signal must never stop the app.
  static void _play(
    String name,
    List<Beat> beats,
    Future<void> Function()? spare,
  ) {
    _last = name;
    unawaited(() async {
      try {
        final played = await _host.invokeMethod<bool>('vibrate', {
          'name': name,
          'times': [for (final (time, _) in beats) time],
          'strengths': [for (final (_, strength) in beats) strength],
        });
        if (played ?? false) return;
      } catch (_) {
        // The spare signal is next.
      }
      if (spare != null) _spare(spare);
    }());
  }

  static void _spare(Future<void> Function() signal) =>
      unawaited(signal().catchError((Object _) {}));
}
