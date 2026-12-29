import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'activity.dart';
import 'diary_look.dart';
import 'energy.dart';
import 'haptics.dart';
import 'look.dart';
import 'store.dart';
import 'today.dart';
import 'words_diary.dart';

typedef MonthFound = ({List<DayTotal> days, List<Activity> moves});

/// A calendar of deficits, or of activities. Tap a day to open it.
class MonthPage extends StatefulWidget {
  const MonthPage({super.key, required this.diary, required this.actions});
  final Diary diary;
  final List<Widget> actions;

  @override
  State<MonthPage> createState() => _MonthPageState();
}

class _MonthPageState extends State<MonthPage> {
  /// Months back from the current one.
  int back = 0;
  bool moves = false;

  Diary get diary => widget.diary;
  String tr(String key) => diary.tr(key);

  void turn(int by) {
    if (back + by < 0 || back + by > 600) return;
    Haptics.choice();
    setState(() => back += by);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final first = DateTime(now.year, now.month - back);
    final last = DateTime(first.year, first.month + 1, 0);
    final text = Theme.of(context).textTheme;
    return DiaryPage(
      diary: diary,
      back: false,
      title: tr('month'),
      actions: widget.actions,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 8,
            children: [
              for (final (key, value) in [
                ('deficit', false),
                ('activity', true),
              ])
                ChoiceChip(
                  label: Text(tr(key)),
                  selected: moves == value,
                  onSelected: (_) {
                    Haptics.choice();
                    setState(() => moves = value);
                  },
                ),
            ],
          ),
        ),
        GestureDetector(
          onHorizontalDragEnd: (drag) {
            final speed = drag.primaryVelocity ?? 0;
            if (speed.abs() > 250) turn(speed > 0 ? 1 : -1);
          },
          child: Watch<MonthFound>(
            diary: diary,
            of: dayOf(first),
            load: (store) async => (
              days: await store.totals(dayOf(first), dayOf(last)),
              moves: await store.activities(
                from: dayOf(first),
                to: dayOf(last),
              ),
            ),
            builder: (context, found) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Panel(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => turn(1),
                          tooltip: tr('earlier'),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Expanded(
                          child: Text(
                            '${diary.month(first.month)} ${first.year}',
                            textAlign: TextAlign.center,
                            style: text.titleLarge,
                          ),
                        ),
                        IconButton(
                          onPressed: back == 0 ? null : () => turn(-1),
                          tooltip: tr('later'),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                    // Until the new month is read, the old one would sit under its name.
                    if (found.days.first.day == dayOf(first))
                      calendar(context, first, found),
                    if (!moves) ...[const SizedBox(height: 12), colours()],
                  ],
                ),
                if (moves)
                  ...activities(context, found.moves)
                else
                  sums(context, found.days),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget colours() => Wrap(
    spacing: 14,
    runSpacing: 4,
    children: [
      for (final (key, color, edge) in [
        ('deficit', leaf, leaf),
        ('surplus', mango, mango),
        ('notLogged', Colors.white, line),
      ])
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: color,
                border: Border.all(color: edge, width: 1.5),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                tr(key),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
    ],
  );

  Widget calendar(BuildContext context, DateTime first, MonthFound found) {
    final text = Theme.of(context).textTheme;
    final today = dayOf(DateTime.now());
    // The first of several is the one shown.
    final moved = {for (final one in found.moves) one.day: one.kind};
    final cells = <Widget>[
      for (var i = 1; i < first.weekday; i++) const SizedBox.shrink(),
      for (final day in found.days) cell(context, day, today, moved),
    ];
    // The numbers keep a size that fits seven across. They are also read out,
    // and a tap opens the day in full.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Column(
        children: [
          Row(
            children: [
              for (final name in dayNames[diary.locale]!)
                Expanded(
                  child: ExcludeSemantics(
                    child: Text(
                      name.characters.first,
                      textAlign: TextAlign.center,
                      style: text.bodySmall,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          for (var row = 0; row < cells.length; row += 7)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  for (var i = row; i < row + 7; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: SizedBox(
                          height: 56,
                          child: i < cells.length ? cells[i] : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget cell(
    BuildContext context,
    DayTotal day,
    String today,
    Map<String, String> moved,
  ) {
    final text = Theme.of(context).textTheme;
    final future = day.day.compareTo(today) > 0;
    final active = moved.containsKey(day.day);
    final deficit = day.deficit;
    final counted = !moves && deficit != null;
    final (back, front, edge) = moves
        ? active
              ? (leaf, Colors.white, leaf)
              : (Colors.white, soft, line)
        : !counted
        ? (Colors.white, soft, line)
        : !day.complete
        ? (pale, ink, soft)
        : deficit < 0
        ? (mango, ink, mango)
        : (leaf, Colors.white, leaf);
    final said = moves
        ? active
              ? tr('activity')
              : ''
        : deficit == null
        ? tr('notLogged')
        : !day.complete
        ? tr('incomplete')
        : '${tr(deficit < 0 ? 'surplus' : 'deficit')} ${kcalText(deficit.abs())}';
    return Semantics(
      button: !future,
      label: '${diary.longDay(day.day)}${said.isEmpty ? '' : ', $said'}',
      excludeSemantics: true,
      onTap: future ? null : () => open(day.day),
      child: InkWell(
        onTap: future ? null : () => open(day.day),
        borderRadius: BorderRadius.circular(9),
        child: Container(
          decoration: BoxDecoration(
            color: future ? null : back,
            borderRadius: BorderRadius.circular(9),
            border: future
                ? null
                : Border.all(
                    color: day.day == today ? ink : edge,
                    width: day.day == today ? 2.5 : 1.2,
                  ),
          ),
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 1),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${dateOf(day.day).day}',
                style: text.bodySmall?.copyWith(
                  height: 1.1,
                  color: future ? line : front,
                ),
              ),
              if (counted)
                FittedBox(
                  child: Text(
                    // The food that is missing would make the number wrong.
                    day.complete
                        ? '${deficit < 0 ? '+' : '−'}${grouped(deficit.abs())}'
                        : '?',
                    style: text.labelLarge?.copyWith(
                      fontSize: 13,
                      height: 1.1,
                      color: front,
                    ),
                  ),
                )
              else if (moves && active)
                Icon(kindIcon(moved[day.day]!), size: 18, color: front),
            ],
          ),
        ),
      ),
    );
  }

  void open(String day) => unawaited(
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DayPage(diary: diary, day: day),
      ),
    ),
  );

  Widget sums(BuildContext context, List<DayTotal> days) {
    final text = Theme.of(context).textTheme;
    // Today is still going on, so it would pull the average.
    final today = dayOf(DateTime.now());
    final whole = days.where((day) => day.day.compareTo(today) < 0);
    final average = averageOf(whole);
    if (days.every((day) => day.body == null)) {
      return Panel(
        title: tr('wantDeficit'),
        children: [
          Text(tr('wantDeficitText'), style: text.bodyLarge),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: () => unawaited(openBody(context, diary)),
            child: Text(tr('setProfile')),
          ),
        ],
      );
    }
    if (average == null) {
      return NoticeBox(icon: Icons.event_note, text: tr('monthEmpty'));
    }
    final total = average.deficit * average.days;
    return Panel(
      title: tr(average.deficit < 0 ? 'averageSurplus' : 'averageDeficit'),
      children: [
        BigFigure(grouped(average.deficit.abs()), 'kcal'),
        Text(
          diary.say(total < 0 ? 'monthSumSurplus' : 'monthSum', {
            'n': average.days,
            'total': grouped(total.abs()),
          }),
          style: text.bodyLarge,
        ),
        const SizedBox(height: 6),
        Text(tr('monthNote'), style: text.bodySmall),
      ],
    );
  }

  List<Widget> activities(BuildContext context, List<Activity> all) {
    if (all.isEmpty) {
      return [
        NoticeBox(icon: Icons.directions_run, text: tr('monthNoActivity')),
      ];
    }
    return [
      Panel(
        title: tr('monthTotal'),
        children: [const SizedBox(height: 6), activityFigures(diary, all)],
      ),
      Panel(
        title: tr('recorded'),
        children: [
          for (final (index, one) in all.indexed) ...[
            if (index > 0) const Divider(height: 1),
            activityLine(
              diary,
              one,
              () => unawaited(openActivity(context, diary, one.id!)),
              dated: true,
            ),
          ],
        ],
      ),
    ];
  }
}
