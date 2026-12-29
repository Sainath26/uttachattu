import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'activity.dart';
import 'diary_look.dart';
import 'energy.dart';
import 'haptics.dart';
import 'look.dart';
import 'route_map.dart';
import 'store.dart';
import 'track.dart';

typedef RecorderReply = ({
  String state,
  String text,
  DateTime now,
  double? accuracy,
  (double lat, double lon)? here,
});

/// The Android service that writes down where the phone is.
class Recorder {
  const Recorder();
  static const _host = MethodChannel('uttachathu/host');

  /// Replaced in tests.
  static Recorder phone = const Recorder();

  /// Whether a recording is going on, also while its screen is closed.
  static final running = ValueNotifier(false);

  /// precise, approximate, denied, or off.
  Future<String> location({required bool ask}) async =>
      await _host.invokeMethod<String>('location', {'ask': ask}) ?? 'denied';
  Future<void> openLocation() => _host.invokeMethod('openLocation');
  Future<void> openSettings() => _host.invokeMethod('openSettings');
  Future<void> allowNotice() => _host.invokeMethod('allowNotifications');
  Future<void> watch(bool on) => _host.invokeMethod('recordWatch', {'on': on});
  Future<void> start(String kind, String title, String text) =>
      _host.invokeMethod('recordStart', {
        'kind': kind,
        'title': title,
        'text': text,
      });
  Future<void> reopen(String title, String text) =>
      _host.invokeMethod('recordReopen', {'title': title, 'text': text});
  Future<void> pause() => _host.invokeMethod('recordPause');
  Future<void> resume() => _host.invokeMethod('recordResume');
  Future<void> stop() => _host.invokeMethod('recordStop');
  Future<void> discard() => _host.invokeMethod('recordDiscard');

  /// What was written after the first [from] characters.
  Future<RecorderReply> read(int from) async {
    final reply = (await _host.invokeMapMethod<String, Object?>('recordRead', {
      'from': from,
    }))!;
    final lat = reply['lat'] as double?, lon = reply['lon'] as double?;
    return (
      state: reply['state']! as String,
      text: reply['text']! as String,
      now: DateTime.fromMillisecondsSinceEpoch(reply['now']! as int),
      accuracy: reply['accuracy'] as double?,
      here: lat == null || lon == null ? null : (lat, lon),
    );
  }
}

/// Puts the finished recording in the diary. The file goes only after that.
Future<int?> saveRecording(Diary diary) async {
  final phone = Recorder.phone;
  final text = (await phone.read(0)).text;
  final track = Track.of('$text\n');
  final start = track.start;
  if (start == null) {
    await phone.discard();
    return null;
  }
  final day = dayOf(start), moving = track.moving();
  final id = await diary.store.saveActivity(
    Activity(
      at: start,
      day: day,
      kind: track.kind,
      moving: moving,
      metres: track.metres,
      climb: track.climb,
      kcal: activityKcal(
        await diary.store.body(day),
        day,
        kind: track.kind,
        moving: moving,
        metres: track.metres,
      ),
      gps: true,
    ),
    route: text,
  );
  await phone.discard();
  return id;
}

Future<void> openRecorder(
  BuildContext context,
  Diary diary, {
  String kind = 'walk',
}) async {
  if (await offerUnfinished(context, diary) || !context.mounted) return;
  final navigator = Navigator.of(context);
  final saved = await navigator.push<int>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => RecordPage(diary: diary, kind: kind),
    ),
  );
  if (saved != null && navigator.mounted) {
    await openActivity(navigator.context, diary, saved);
  }
}

/// Offered when Android or a restart ended a recording before it was saved.
/// False when there was none.
Future<bool> offerUnfinished(BuildContext context, Diary diary) async {
  final RecorderReply reply;
  try {
    reply = await Recorder.phone.read(0);
  } catch (_) {
    return false; // no recorder here
  }
  if (!context.mounted) return false;
  Recorder.running.value = ['recording', 'paused'].contains(reply.state);
  if (reply.state != 'stopped') return false;
  final track = Track.of('${reply.text}\n');
  final choice = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(diary.tr('unfinished')),
      content: Text(
        '${diary.tr('k_${track.kind}')} · ${kmText(track.metres)} km · '
        '${clock(track.moving())}\n\n${diary.tr('unfinishedText')}',
      ),
      actions: [
        for (final key in ['discard', 'resume', 'save'])
          TextButton(
            onPressed: () => Navigator.pop(context, key),
            child: Text(diary.tr(key)),
          ),
      ],
    ),
  );
  if (choice == 'discard') await Recorder.phone.discard();
  if (choice == 'save') {
    final id = await saveRecording(diary);
    if (id != null && context.mounted) await openActivity(context, diary, id);
  }
  if (choice == 'resume') {
    try {
      await Recorder.phone.reopen(
        diary.tr('k_${track.kind}'),
        diary.tr('recording'),
      );
    } catch (error) {
      debugPrint('Recording did not go on: $error');
    }
    if (context.mounted) await openRecorder(context, diary, kind: track.kind);
  }
  return true;
}

/// The dark screen of a live activity: getting ready, moving, and paused.
class RecordPage extends StatefulWidget {
  const RecordPage({super.key, required this.diary, required this.kind});
  final Diary diary;
  final String kind;

  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> with WidgetsBindingObserver {
  late String kind = widget.kind;
  final track = Track();
  int have = 0; // characters read so far
  String state = 'none';
  String? location;
  RecorderReply? latest;
  Body? body;
  Timer? timer;
  bool reading = false;
  bool working = false;
  bool locked = false;
  bool failed = false;
  bool seen = true;

  Recorder get phone => Recorder.phone;
  Diary get diary => widget.diary;
  String tr(String key) => diary.tr(key);
  bool get live => state == 'recording' || state == 'paused';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(begin());
  }

  Future<void> begin() async {
    body = await diary.store.body();
    await read();
    if (!mounted) return;
    if (!live) await checkLocation(ask: false);
    if (!mounted) return;
    timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(read()),
    );
  }

  Future<void> checkLocation({required bool ask}) async {
    final found = await phone.location(ask: ask);
    if (!mounted) return;
    setState(() => location = found);
    if (found == 'precise' && !live && seen) await phone.watch(true);
  }

  Future<void> read() async {
    if (reading || !seen) return;
    reading = true;
    try {
      final reply = await phone.read(have);
      if (!mounted) return;
      final known = live;
      setState(() {
        latest = reply;
        state = reply.state;
        if (live) {
          have += reply.text.length;
          track.read(reply.text);
          kind = track.kind;
        }
      });
      Recorder.running.value = live;
      // Android ended it while this screen was open. What there is is kept.
      if (known && state == 'stopped') await finish();
    } catch (error) {
      debugPrint('Recording could not be read: $error');
    } finally {
      reading = false;
    }
  }

  Future<void> act(Future<void> Function() what) async {
    if (working) return;
    setState(() {
      working = true;
      failed = false;
    });
    try {
      await what();
    } catch (error) {
      debugPrint('Recorder: $error');
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  void start() => unawaited(
    act(() async {
      try {
        await phone.allowNotice();
      } catch (_) {
        // The recording works without its notification being shown.
      }
      await phone.start(kind, tr('k_$kind'), tr('recording'));
      await phone.watch(false);
      Haptics.photoTaken();
      await read();
    }),
  );

  void pause() => unawaited(
    act(() async {
      await phone.pause();
      Haptics.cancelled();
      await read();
    }),
  );

  void resume() => unawaited(
    act(() async {
      await phone.resume();
      Haptics.photoTaken();
      await read();
    }),
  );

  Future<void> finish() => act(() async {
    timer?.cancel();
    await phone.stop();
    final id = await saveRecording(diary);
    Recorder.running.value = false;
    Haptics.resultReady();
    if (mounted) Navigator.pop(context, id);
  });

  Future<void> discard() async {
    if (!await askToDelete(
      context,
      diary,
      tr('discardAsk'),
      tr('deleteForGood'),
    )) {
      return;
    }
    await act(() async {
      timer?.cancel();
      await phone.discard();
      Recorder.running.value = false;
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    seen = state == AppLifecycleState.resumed;
    if (seen) {
      unawaited(read());
      // Location may have been allowed in Android's settings.
      if (!live) unawaited(checkLocation(ask: false));
    } else if (state == AppLifecycleState.paused && !live) {
      unawaited(phone.watch(false));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    unawaited(phone.watch(false).catchError((_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !locked,
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        systemNavigationBarColor: night,
      ),
      child: Theme(
        data: stageTheme,
        child: Scaffold(
          backgroundColor: night,
          body: LayoutBuilder(
            builder: (context, box) {
              final large = MediaQuery.textScalerOf(context).scale(10) > 13;
              final low = large || box.maxHeight < 640;
              final map = RouteMap(
                diary: diary,
                sections: track.sections,
                dark: true,
                live: true,
                here: latest?.here,
              );
              final rest = SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                  child: DiaryPage.middle(
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: live ? moving() : getReady(),
                    ),
                  ),
                ),
              );
              return Stack(
                children: [
                  low
                      ? SingleChildScrollView(
                          child: Column(
                            children: [
                              SizedBox(height: 200, child: map),
                              rest,
                            ],
                          ),
                        )
                      : Column(
                          children: [
                            Expanded(child: map),
                            rest,
                          ],
                        ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: IconButton.filled(
                        onPressed: () => Navigator.maybePop(context),
                        tooltip: tr(live ? 'back' : 'close'),
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xd926322c),
                          foregroundColor: Colors.white,
                        ),
                        icon: Icon(
                          live ? Icons.keyboard_arrow_down : Icons.close,
                        ),
                      ),
                    ),
                  ),
                  if (locked) shield(),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  /// Takes every touch, so that a pocket cannot stop the recording.
  Widget shield() => Positioned.fill(
    child: Semantics(
      button: true,
      label: tr('unlock'),
      onTap: () => setState(() => locked = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () {
          Haptics.cancelled();
          setState(() => locked = false);
        },
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            child: Container(
              margin: const EdgeInsets.all(18),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                color: mango,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, color: ink),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      tr('unlock'),
                      style: Theme.of(
                        context,
                      ).textTheme.titleMedium?.copyWith(color: ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget note(IconData icon, String words) => Row(
    children: [
      Icon(icon, color: mango, size: 22),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          words,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(color: Colors.white),
        ),
      ),
    ],
  );

  List<Widget> getReady() {
    final found = latest?.accuracy;
    final good = found != null && found <= Track.vague;
    final (text, action, press) = switch (location) {
      'precise' => (null, null, null),
      'off' => ('locationOff', 'openSettings', phone.openLocation),
      'approximate' => ('locationVague', 'openSettings', phone.openSettings),
      _ => ('locationWhy', 'allowLocation', () => checkLocation(ask: true)),
    };
    return [
      Wrap(
        spacing: 8,
        children: [
          for (final one in tracked)
            ChoiceChip(
              avatar: Icon(
                kindIcon(one),
                size: 20,
                color: one == kind ? ink : Colors.white,
              ),
              showCheckmark: false,
              label: Text(tr('k_$one')),
              labelStyle: stageTheme.textTheme.labelLarge?.copyWith(
                color: one == kind ? ink : Colors.white,
              ),
              backgroundColor: const Color(0xff26322c),
              selectedColor: mango,
              side: BorderSide.none,
              selected: one == kind,
              onSelected: (_) {
                Haptics.choice();
                setState(() => kind = one);
              },
            ),
        ],
      ),
      const SizedBox(height: 14),
      if (failed) ...[
        note(Icons.error_outline, tr('recordFailed')),
        const SizedBox(height: 12),
      ],
      if (location == null)
        const SizedBox(height: 24)
      else if (text != null) ...[
        note(Icons.location_on_outlined, tr(text)),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: () => unawaited(press!()),
          child: Text(tr(action!)),
        ),
      ] else ...[
        Semantics(
          liveRegion: true,
          child: note(
            good ? Icons.gps_fixed : Icons.gps_not_fixed,
            good
                ? diary.say('gpsReady', {'n': found.round()})
                : tr('gpsSearching'),
          ),
        ),
        const SizedBox(height: 18),
        Center(
          child: _RoundButton(
            icon: Icons.play_arrow_rounded,
            label: tr('start'),
            onPressed: working ? null : start,
          ),
        ),
        if (!good)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              tr('gpsEarly'),
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: Colors.white70),
            ),
          ),
      ],
    ];
  }

  List<Widget> moving() {
    final time = track.moving(state == 'paused' ? null : latest?.now);
    final kcal = activityKcal(
      body,
      dayOf(DateTime.now()),
      kind: kind,
      moving: time,
      metres: track.metres,
    );
    final weak =
        state == 'recording' &&
        (latest?.accuracy == null || latest!.accuracy! > Track.vague);
    final text = Theme.of(context).textTheme;
    return [
      Text(
        tr(state == 'paused' ? 'paused' : 'distance'),
        textAlign: TextAlign.center,
        style: text.titleMedium?.copyWith(color: const Color(0xffb9c6bf)),
      ),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '${kmText(track.metres)} km',
          style: text.displayLarge?.copyWith(
            color: Colors.white,
            fontSize: 74,
            fontWeight: FontWeight.w600,
            letterSpacing: -2,
            height: 1.1,
          ),
        ),
      ),
      const SizedBox(height: 10),
      Figures(
        [
          (clock(time), tr('time')),
          kind == 'ride'
              ? (speedText(track.metres, time) ?? '–', 'km/h')
              : (paceText(track.metres, time) ?? '–', tr('pace')),
          if (body != null)
            (kcal == null ? '–' : grouped(kcal), tr('kcalAbout')),
        ],
        color: Colors.white,
        faint: const Color(0xffb9c6bf),
      ),
      if (weak) ...[
        const SizedBox(height: 12),
        note(Icons.gps_off, tr('gpsWeak')),
      ],
      if (failed) ...[
        const SizedBox(height: 12),
        note(Icons.error_outline, tr('recordFailed')),
      ],
      const SizedBox(height: 18),
      if (state == 'paused') ...[
        FilledButton.icon(
          onPressed: working ? null : resume,
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(tr('resume')),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: working ? null : finish,
          icon: const Icon(Icons.flag_outlined),
          label: Text(tr('finish')),
        ),
        TextButton(
          onPressed: working ? null : discard,
          child: Text(tr('discard')),
        ),
      ] else
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              onPressed: () {
                Haptics.choice();
                setState(() => locked = true);
              },
              tooltip: tr('lock'),
              iconSize: 26,
              padding: const EdgeInsets.all(16),
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xff2a3530),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.lock_outline),
            ),
            _RoundButton(
              icon: Icons.pause_rounded,
              label: tr('pause'),
              onPressed: working ? null : pause,
            ),
            const SizedBox(width: 58),
          ],
        ),
    ];
  }
}

/// The yellow button of a live screen, as on the camera.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onPressed != null,
    child: InkWell(
      onTap: onPressed,
      onTapDown: onPressed == null ? null : (_) => Haptics.pressed(),
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          children: [
            Container(
              width: 80,
              height: 80,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
              ),
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: mango,
                ),
                child: Icon(icon, color: ink, size: 40),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(color: Colors.white),
            ),
          ],
        ),
      ),
    ),
  );
}
