import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'activity.dart';
import 'body.dart';
import 'diary_look.dart';
import 'dish.dart';
import 'energy.dart';
import 'food.dart';
import 'look.dart';
import 'packs.dart';
import 'record.dart';
import 'store.dart';

typedef DayFound = ({
  DayTotal total,
  List<Meal> meals,
  List<Activity> moves,
  List<SavedPack> packs,
});

Future<DayFound> readDay(Store store, String day) async => (
  total: await store.total(day),
  meals: await store.meals(day),
  moves: await store.activities(from: day, to: day),
  packs: await store.packs(limit: 3),
);

Future<void> openBody(BuildContext context, Diary diary) async {
  final now = await diary.store.body();
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => BodyPage(diary: diary, now: now),
    ),
  );
}

/// An earlier day, opened from the month. Food and activity can still be added.
class DayPage extends StatelessWidget {
  const DayPage({super.key, required this.diary, required this.day});
  final Diary diary;
  final String day;

  @override
  Widget build(BuildContext context) => DiaryPage(
    diary: diary,
    title: diary.longDay(day),
    children: [DayCards(diary: diary, day: day)],
  );
}

/// The deficit, the food and the activity of one day.
class DayCards extends StatelessWidget {
  const DayCards({super.key, required this.diary, required this.day});
  final Diary diary;
  final String day;

  String tr(String key) => diary.tr(key);

  @override
  Widget build(BuildContext context) => Watch<DayFound>(
    diary: diary,
    of: day,
    load: (store) => readDay(store, day),
    builder: (context, found) {
      final today = day == dayOf(DateTime.now());
      final known = found.total.body != null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (known) ...[
            totals(context, found.total, today),
            if (today) twoButtons(context),
          ] else if (today) ...[
            scanFirst(context),
            if (found.packs.isNotEmpty) latest(context, found.packs),
          ],
          eaten(context, found.meals),
          moved(context, found.moves, today && !known),
          if (!known) invitation(context),
        ],
      );
    },
  );

  Widget twoButtons(BuildContext context) {
    final buttons = [
      FilledButton.icon(
        onPressed: diary.scan,
        icon: const Icon(Icons.photo_camera_outlined),
        label: Text(tr('scanPack')),
      ),
      OutlinedButton.icon(
        onPressed: () => unawaited(openRecorder(context, diary)),
        icon: const Icon(Icons.directions_run),
        label: Text(tr('startActivity')),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: LayoutBuilder(
        builder: (context, box) =>
            // Only English is short enough to stand side by side.
            diary.locale != 'en-IN' ||
                box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 330
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  buttons.first,
                  const SizedBox(height: 8),
                  buttons.last,
                ],
              )
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: buttons.first),
                    const SizedBox(width: 8),
                    Expanded(child: buttons.last),
                  ],
                ),
              ),
      ),
    );
  }

  Widget totals(BuildContext context, DayTotal total, bool today) {
    final text = Theme.of(context).textTheme;
    final rest = total.rest, used = total.used, deficit = total.deficit;
    if (rest == null || used == null) {
      return Panel(
        title: tr('eaten'),
        children: [
          BigFigure(grouped(total.eaten), 'kcal'),
          const SizedBox(height: 8),
          Text(tr('under18'), style: text.bodySmall),
        ],
      );
    }
    final most = used > total.eaten ? used : total.eaten;
    return Panel(
      title: deficit == null
          ? tr(today ? 'usedMidnight' : 'usedDay')
          : tr(deficit < 0 ? 'surplus' : 'deficit'),
      children: [
        BigFigure(grouped((deficit ?? used).abs()), 'kcal'),
        Text(
          deficit == null
              ? tr(today ? 'logToSee' : 'notLoggedText')
              : diary.say('sum', {
                  'used': grouped(used),
                  'eaten': grouped(total.eaten),
                }),
          style: text.bodyMedium?.copyWith(color: soft),
        ),
        if (total.unknown > 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline, size: 20, color: soft),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('incompleteText'))),
              ],
            ),
          ),
        const SizedBox(height: 16),
        _Meter(
          name: tr(today ? 'usedMidnight' : 'usedDay'),
          amount: used,
          most: most,
          parts: [(rest, leaf), (total.moved, const Color(0xff4d8a70))],
        ),
        const SizedBox(height: 10),
        _Meter(
          name: tr(today ? 'eatenSoFar' : 'eaten'),
          amount: total.eaten,
          most: most,
          parts: [(total.eaten, mango)],
        ),
        const SizedBox(height: 10),
        Text(
          diary.say('restAndMoved', {
            'rest': grouped(rest),
            'moved': grouped(total.moved),
          }),
          style: text.bodySmall,
        ),
        Text(tr('estimate'), style: text.bodySmall),
      ],
    );
  }

  Widget scanFirst(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Panel(
      children: [
        const SizedBox(height: 4),
        Text(tr('whatInPack'), style: text.headlineSmall),
        const SizedBox(height: 4),
        Text(
          tr('whatInPackText'),
          style: text.bodyLarge?.copyWith(color: soft),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: diary.scan,
          icon: const Icon(Icons.photo_camera_outlined),
          label: Text(tr('scanPack')),
        ),
      ],
    );
  }

  Widget latest(BuildContext context, List<SavedPack> packs) => Panel(
    title: tr('latestPacks'),
    children: [
      for (final (index, pack) in packs.indexed) ...[
        if (index > 0) const Divider(height: 1),
        packLine(
          diary,
          pack,
          () => unawaited(openPack(context, diary, pack.id)),
        ),
      ],
    ],
  );

  Widget invitation(BuildContext context) => Panel(
    title: tr('wantDeficit'),
    children: [
      Text(tr('wantDeficitText'), style: Theme.of(context).textTheme.bodyLarge),
      const SizedBox(height: 14),
      OutlinedButton(
        onPressed: () => unawaited(openBody(context, diary)),
        child: Text(tr('setProfile')),
      ),
    ],
  );

  Widget eaten(BuildContext context, List<Meal> meals) => Panel(
    title: tr('eaten'),
    children: [
      for (final meal in meals) ...[
        DiaryLine(
          icon: meal.packId == null
              ? Icons.restaurant
              : Icons.inventory_2_outlined,
          title: meal.name,
          detail: [
            tr(meal.slot),
            if (meal.amount case final amount?)
              dishUnits.contains(meal.unit)
                  ? '${mealAmount(amount)} × ${tr('u_${meal.unit}')}'
                  : '${mealAmount(amount)} '
                        '${meal.unit == 'serving' ? tr('servings') : meal.unit}',
            if (meal.guess) tr('estimated'),
          ].join(' · '),
          value: meal.kcal == null ? '– kcal' : kcalText(meal.kcal!),
          onTap: () => unawaited(openFood(context, diary, meal: meal)),
        ),
        const Divider(height: 1),
      ],
      DiaryLine(
        icon: Icons.add,
        title: tr('addFood'),
        onTap: () => unawaited(openFood(context, diary, day: day)),
      ),
    ],
  );

  static String mealAmount(double amount) =>
      amount.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');

  Widget moved(BuildContext context, List<Activity> moves, bool start) => Panel(
    title: tr('activity'),
    children: [
      for (final one in moves) ...[
        activityLine(
          diary,
          one,
          () => unawaited(openActivity(context, diary, one.id!)),
        ),
        const Divider(height: 1),
      ],
      if (start) ...[
        DiaryLine(
          icon: Icons.directions_run,
          title: tr('startActivity'),
          detail: tr('startActivityText'),
          onTap: () => unawaited(openRecorder(context, diary)),
        ),
        const Divider(height: 1),
      ],
      DiaryLine(
        icon: Icons.add,
        title: tr('byHand'),
        onTap: () => unawaited(openByHand(context, diary, day: day)),
      ),
    ],
  );
}

/// An amount as a bar, against the larger of the two that are compared.
class _Meter extends StatelessWidget {
  const _Meter({
    required this.name,
    required this.amount,
    required this.most,
    required this.parts,
  });
  final String name;
  final double amount;
  final double most;
  final List<(double, Color)> parts;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(name, style: text.bodyMedium)),
              const SizedBox(width: 8),
              Text(grouped(amount), style: text.titleMedium),
            ],
          ),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: Container(
              height: 22,
              color: pale,
              child: LayoutBuilder(
                builder: (context, box) => Row(
                  children: [
                    for (final (part, color) in parts)
                      Container(
                        width: most <= 0
                            ? 0
                            : (box.maxWidth * part / most).clamp(
                                0,
                                box.maxWidth,
                              ),
                        color: color,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
