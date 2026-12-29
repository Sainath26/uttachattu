import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'diary_look.dart';
import 'energy.dart';
import 'haptics.dart';
import 'look.dart';
import 'record.dart';
import 'route_map.dart';
import 'ruler.dart';
import 'store.dart';
import 'track.dart';

IconData kindIcon(String kind) => switch (kind) {
  'walk' => Icons.directions_walk,
  'run' => Icons.directions_run,
  'ride' => Icons.directions_bike,
  'yoga' => Icons.self_improvement,
  'swim' => Icons.pool,
  'badminton' => Icons.sports_tennis,
  'cricket' => Icons.sports_cricket,
  'football' => Icons.sports_soccer,
  'dance' => Icons.music_note,
  _ => Icons.fitness_center,
};

String activityName(Diary diary, Activity activity) =>
    activity.name.isEmpty ? diary.tr('k_${activity.kind}') : activity.name;

DiaryLine activityLine(
  Diary diary,
  Activity activity,
  VoidCallback onTap, {
  bool dated = false,
}) => DiaryLine(
  icon: kindIcon(activity.kind),
  title: activityName(diary, activity),
  detail: [
    if (dated) diary.shortDay(activity.day),
    if (activity.metres case final metres?) '${kmText(metres)} km',
    clock(activity.moving),
  ].join(' · '),
  value: activity.kcal == null ? null : kcalText(activity.kcal!),
  onTap: onTap,
);

Future<void> openActivity(BuildContext context, Diary diary, int id) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ActivityPage(diary: diary, id: id),
      ),
    );

Future<void> openByHand(
  BuildContext context,
  Diary diary, {
  String? day,
  Activity? activity,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => HandPage(
      diary: diary,
      day: activity?.day ?? day ?? dayOf(DateTime.now()),
      activity: activity,
    ),
  ),
);

/// Totals of several activities: distance, time and calories.
Widget activityFigures(Diary diary, List<Activity> all) {
  final metres = all.fold(0.0, (sum, one) => sum + (one.metres ?? 0));
  final time = all.fold(Duration.zero, (sum, one) => sum + one.moving);
  final counted = all.where((one) => one.kcal != null);
  return Figures([
    ((metres / 1000).toStringAsFixed(1), 'km'),
    (
      '${time.inHours}:${'${time.inMinutes % 60}'.padLeft(2, '0')}',
      diary.tr('hours'),
    ),
    (
      counted.isEmpty
          ? '–'
          : grouped(counted.fold(0.0, (sum, one) => sum + one.kcal!)),
      'kcal',
    ),
  ]);
}

/// The Activity tab: start one, and look at earlier ones.
class ActivitiesPage extends StatelessWidget {
  const ActivitiesPage({super.key, required this.diary, required this.actions});
  final Diary diary;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final tr = diary.tr;
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    final week = dayOf(DateTime(now.year, now.month, now.day - 6));
    return DiaryPage(
      diary: diary,
      back: false,
      title: tr('activity'),
      actions: actions,
      children: [
        Panel(
          title: tr('startOne'),
          children: [
            const SizedBox(height: 6),
            for (final kind in tracked)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FilledButton.icon(
                  onPressed: () =>
                      unawaited(openRecorder(context, diary, kind: kind)),
                  style: FilledButton.styleFrom(
                    alignment: Alignment.centerLeft,
                  ),
                  icon: Icon(kindIcon(kind)),
                  label: Text(tr('k_$kind')),
                ),
              ),
            OutlinedButton.icon(
              onPressed: () => unawaited(openByHand(context, diary)),
              style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
              icon: const Icon(Icons.edit_outlined),
              label: Text(tr('byHand')),
            ),
          ],
        ),
        Watch(
          diary: diary,
          of: week,
          load: (store) => store.activities(),
          builder: (context, all) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (all.isEmpty)
                NoticeBox(icon: Icons.directions_run, text: tr('noActivities'))
              else ...[
                Panel(
                  title: tr('lastSeven'),
                  children: [
                    const SizedBox(height: 6),
                    activityFigures(diary, [
                      for (final one in all)
                        if (one.day.compareTo(week) >= 0) one,
                    ]),
                  ],
                ),
                Panel(
                  title: tr('recorded'),
                  children: [
                    for (final (index, one) in all.take(60).indexed) ...[
                      if (index > 0) const Divider(height: 1),
                      activityLine(
                        diary,
                        one,
                        () => unawaited(openActivity(context, diary, one.id!)),
                        dated: true,
                      ),
                    ],
                    if (all.length > 60)
                      Text(tr('olderInMonth'), style: text.bodySmall),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Sport, minutes and effort for what GPS does not follow.
class HandPage extends StatefulWidget {
  const HandPage({
    super.key,
    required this.diary,
    required this.day,
    this.activity,
  });
  final Diary diary;
  final String day;
  final Activity? activity;

  @override
  State<HandPage> createState() => _HandPageState();
}

class _HandPageState extends State<HandPage> {
  static const longest = 360;
  late String kind = widget.activity?.kind ?? 'gym';
  late String day = widget.day;
  late int minutes = widget.activity?.moving.inMinutes ?? 30;
  late int level = widget.activity?.level ?? 1;
  late final km = TextEditingController(
    text: widget.activity?.metres == null
        ? ''
        : shortKm(widget.activity!.metres!),
  );
  List<Body> bodies = [];
  bool saving = false;

  static String shortKm(double metres) =>
      kmText(metres).replaceFirst(RegExp(r'\.?0+$'), '');

  Diary get diary => widget.diary;
  String tr(String key) => diary.tr(key);
  Duration get moving => Duration(minutes: minutes);
  double? get metres {
    if (!tracked.contains(kind)) return null;
    final typed = double.tryParse(km.text.replaceAll(',', '.'));
    return typed == null || typed <= 0 ? null : typed * 1000;
  }

  double? get kcal => activityKcal(
    Store.bodyOn(bodies, day),
    day,
    kind: kind,
    moving: moving,
    metres: metres,
    level: metres == null ? level : null,
  );

  @override
  void initState() {
    super.initState();
    unawaited(
      diary.store.bodies().then((found) {
        if (mounted) setState(() => bodies = found);
      }),
    );
  }

  @override
  void dispose() {
    km.dispose();
    super.dispose();
  }

  void chooseKind(String next) => setState(() {
    kind = next;
    if (levels[kind]![level] == null) {
      level = levels[kind]!.indexWhere((met) => met != null);
    }
  });

  Future<void> chooseDay() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: dateOf(day),
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (date != null && mounted) setState(() => day = dayOf(date));
  }

  Future<void> save() async {
    if (saving) return;
    saving = true;
    final now = DateTime.now(), old = widget.activity, date = dateOf(day);
    await diary.store.saveActivity(
      Activity(
        id: old?.id,
        at: old != null && old.day == day
            ? old.at
            : day == dayOf(now)
            ? now
            : DateTime(date.year, date.month, date.day, 12),
        day: day,
        kind: kind,
        name: old?.name ?? '',
        moving: moving,
        metres: metres,
        kcal: kcal,
        level: metres == null ? level : null,
        gps: false,
      ),
    );
    Haptics.answerReady();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final used = kcal;
    return DiaryPage(
      diary: diary,
      title: tr('byHand'),
      detail: diary.shortDay(day),
      bottom: FilledButton(
        onPressed: minutes > 0 ? save : null,
        child: Text(tr('save')),
      ),
      children: [
        Panel(
          title: tr('whatDone'),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final one in levels.keys)
                  ChoiceChip(
                    avatar: Icon(
                      kindIcon(one),
                      size: 19,
                      color: one == kind ? Colors.white : leaf,
                    ),
                    showCheckmark: false,
                    label: Text(tr('k_$one')),
                    selected: one == kind,
                    onSelected: (_) {
                      Haptics.choice();
                      chooseKind(one);
                    },
                  ),
              ],
            ),
          ],
        ),
        Panel(
          title: tr('howLong'),
          children: [
            BigNumber(
              label: tr('howLong'),
              text: '$minutes',
              unit: tr('minutes'),
              rest: '',
              onTyped: (typed) =>
                  setState(() => minutes = typed.clamp(0, longest)),
            ),
            Ruler(
              value: minutes.toDouble(),
              steps: longest,
              describe: (step) => '$step ${tr('minutes')}',
              onChanged: (step) => setState(() => minutes = step),
            ),
          ],
        ),
        if (tracked.contains(kind))
          Panel(
            title: tr('distanceMaybe'),
            children: [
              const SizedBox(height: 4),
              TextField(
                controller: km,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                  LengthLimitingTextInputFormatter(6),
                ],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  suffixText: 'km',
                  semanticCounterText: tr('distance'),
                ),
              ),
            ],
          ),
        if (metres == null)
          Panel(
            title: tr('effort'),
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final (index, key) in const [
                    'easy',
                    'steady',
                    'hard',
                  ].indexed)
                    if (levels[kind]![index] != null)
                      ChoiceChip(
                        label: Text(tr(key)),
                        selected: level == index,
                        onSelected: (_) {
                          Haptics.choice();
                          setState(() => level = index);
                        },
                      ),
                ],
              ),
            ],
          ),
        Panel(
          title: tr('when'),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: chooseDay,
                icon: const Icon(Icons.event_outlined),
                label: Text(diary.shortDay(day)),
              ),
            ),
          ],
        ),
        if (used != null)
          Panel(
            title: tr('used'),
            children: [
              BigFigure(grouped(used), 'kcal', size: 44),
              Text(tr('aboveRest'), style: text.bodySmall),
            ],
          )
        else
          NoticeBox(text: tr('kcalNeedsProfile')),
      ],
    );
  }
}

/// One activity: the map, the numbers and each kilometre.
class ActivityPage extends StatelessWidget {
  const ActivityPage({super.key, required this.diary, required this.id});
  final Diary diary;
  final int id;

  @override
  Widget build(BuildContext context) => Watch<({Activity one, Track? track})?>(
    diary: diary,
    of: id,
    load: (store) async {
      final one = await store.activity(id);
      if (one == null) return null;
      final route = await store.route(id);
      return (one: one, track: route == null ? null : Track.of(route));
    },
    builder: (context, found) => found == null
        ? DiaryPage(
            diary: diary,
            title: diary.tr('activity'),
            children: const [],
          )
        : page(context, found.one, found.track),
  );

  Future<void> rename(BuildContext context, Activity one) async {
    final name = await askName(context, diary, activityName(diary, one));
    if (name != null) await diary.store.saveActivity(one.changed(name: name));
  }

  Future<void> remove(BuildContext context, Activity one) async {
    if (!await askToDelete(
      context,
      diary,
      diary.tr('deleteActivity'),
      diary.tr('deleteForGood'),
    )) {
      return;
    }
    if (context.mounted) Navigator.pop(context);
    await diary.store.deleteActivity(one.id!);
  }

  /// A ride saved as a run would get the wrong calories, so they change too.
  Future<void> changeKind(Activity one, String kind) async {
    if (kind == one.kind) return;
    Haptics.choice();
    final body = await diary.store.body(one.day);
    await diary.store.saveActivity(
      one.changed(
        kind: kind,
        kcal: () => activityKcal(
          body,
          one.day,
          kind: kind,
          moving: one.moving,
          metres: one.metres,
          level: one.level,
        ),
      ),
    );
  }

  Widget page(BuildContext context, Activity one, Track? track) {
    final tr = diary.tr;
    final text = Theme.of(context).textTheme;
    final ride = one.kind == 'ride', metres = one.metres;
    final time = TimeOfDay.fromDateTime(one.at).format(context);
    final length = ride ? 5000.0 : 1000.0;
    final splits = track?.splits(length) ?? <Stretch>[];
    return DiaryPage(
      diary: diary,
      title: activityName(diary, one),
      detail: one.gps
          ? '${diary.shortDay(one.day)}, $time'
          : '${diary.shortDay(one.day)} · ${tr('addedByHand')}',
      actions: [
        IconButton(
          onPressed: () => one.gps
              ? rename(context, one)
              : openByHand(context, diary, activity: one),
          tooltip: tr(one.gps ? 'rename' : 'edit'),
          color: ink,
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          onPressed: () => remove(context, one),
          tooltip: tr('delete'),
          color: ink,
          icon: const Icon(Icons.delete_outline),
        ),
      ],
      children: [
        if (track != null && !track.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 260,
                child: RouteMap(diary: diary, sections: track.sections),
              ),
            ),
          ),
        Panel(
          title: metres == null ? tr('time') : tr('distance'),
          children: [
            metres == null
                ? BigFigure('${one.moving.inMinutes}', tr('minutes'))
                : BigFigure(kmText(metres), 'km'),
            const SizedBox(height: 12),
            Figures([
              if (metres != null) (clock(one.moving), tr('time')),
              if (metres != null)
                ride
                    ? (speedText(metres, one.moving) ?? '–', 'km/h')
                    : (paceText(metres, one.moving) ?? '–', tr('pace')),
              (one.kcal == null ? '–' : grouped(one.kcal!), tr('kcalAbout')),
              if (one.climb case final climb?)
                ('${climb.round()} m', tr('climbAbout')),
            ]),
          ],
        ),
        if (one.kcal == null) NoticeBox(text: tr('kcalNeedsProfile')),
        if (splits.isNotEmpty)
          Panel(
            title: tr(ride ? 'eachFive' : 'eachKm'),
            children: [
              const SizedBox(height: 6),
              _Splits(splits, length, ride: ride),
            ],
          ),
        if (one.gps)
          Panel(
            title: tr('kindOf'),
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final kind in tracked)
                    ChoiceChip(
                      label: Text(tr('k_$kind')),
                      selected: kind == one.kind,
                      onSelected: (_) => unawaited(changeKind(one, kind)),
                    ),
                ],
              ),
            ],
          ),
        Text(tr('activityNote'), style: text.bodySmall),
      ],
    );
  }
}

/// A bar for every stretch. Longer is faster.
class _Splits extends StatelessWidget {
  const _Splits(this.splits, this.length, {required this.ride});
  final List<Stretch> splits;
  final double length;
  final bool ride;

  static double speed(Stretch split) =>
      split.metres / (split.time.inMilliseconds / 1000).clamp(.1, 1e9);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final top = splits.map(speed).reduce((a, b) => a > b ? a : b);
    return Column(
      children: [
        for (final (index, split) in splits.indexed)
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(44),
                    child: Text(
                      split.metres < length - 1
                          ? kmText(split.metres)
                          : '${((index + 1) * length / 1000).round()}',
                      style: text.bodyMedium,
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: (speed(split) / top).clamp(.05, 1),
                        child: Container(
                          height: 20,
                          decoration: BoxDecoration(
                            color: mango,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    (ride
                            ? speedText(split.metres, split.time)
                            : paceText(split.metres, split.time)) ??
                        '–',
                    style: text.titleMedium,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
