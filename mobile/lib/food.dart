import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'diary_look.dart';
import 'dish.dart';
import 'energy.dart';
import 'haptics.dart';
import 'look.dart';
import 'packs.dart';
import 'portion.dart';
import 'ruler.dart';
import 'store.dart';

const slots = ['breakfast', 'lunch', 'snack', 'dinner'];
const _hours = [9, 13, 17, 20];

Future<void> openFood(
  BuildContext context,
  Diary diary, {
  String? day,
  SavedPack? pack,
  Meal? meal,
}) async {
  var from = pack;
  if (meal?.packId case final int id) from = await diary.store.pack(id);
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => FoodPage(
        diary: diary,
        day: meal?.day ?? day ?? dayOf(DateTime.now()),
        pack: from,
        meal: meal,
      ),
    ),
  );
}

/// What was eaten: part of a saved pack, or typed in.
class FoodPage extends StatefulWidget {
  const FoodPage({
    super.key,
    required this.diary,
    required this.day,
    this.pack,
    this.meal,
  });
  final Diary diary;
  final String day;
  final SavedPack? pack;

  /// The entry being changed. Null for a new one.
  final Meal? meal;

  @override
  State<FoodPage> createState() => _FoodPageState();
}

class _FoodPageState extends State<FoodPage> {
  late SavedPack? pack = widget.pack;
  late bool typing = widget.pack == null;
  late final name = TextEditingController(text: widget.meal?.name ?? '');
  late final kcal = TextEditingController(
    text: widget.meal?.kcal == null ? '' : '${widget.meal!.kcal!.round()}',
  );
  final inPack = TextEditingController();
  late String slot = widget.meal?.slot ?? slotNow();
  late double amount = widget.meal?.amount ?? usual;
  bool counting = false;
  int? pieces;
  bool saving = false;

  /// What Sarvam AI said about the typed dish, and how much of it was eaten.
  late Dish? dish = switch (widget.meal) {
    Meal(guess: true, :final kcal?, :final amount?, :final unit?)
        when amount > 0 =>
      Dish(unit: unit, kcal: kcal / amount),
    _ => null,
  };
  late double count = widget.meal?.amount ?? 1;

  /// The number in the box is still the estimate.
  late bool guess = dish != null;
  bool asking = false;
  String? noDish; // why there is no estimate
  late final api = diary.api ?? ScanApi();

  Diary get diary => widget.diary;
  String tr(String key) => diary.tr(key);
  PackEnergy? get energy => pack == null ? null : PackEnergy.of(pack!.result);

  static String slotNow() => switch (DateTime.now().hour) {
    >= 4 && < 11 => 'breakfast',
    >= 11 && < 16 => 'lunch',
    >= 16 && < 19 => 'snack',
    _ => 'dinner',
  };

  /// The whole pack when it is small, else what the label counts in.
  double get usual {
    final found = energy;
    if (found == null) return 100;
    final size = found.size;
    return size != null && size <= 300 ? size : found.per;
  }

  @override
  void dispose() {
    name.dispose();
    kcal.dispose();
    inPack.dispose();
    if (diary.api == null) api.dispose();
    super.dispose();
  }

  void choose(SavedPack next) => setState(() {
    pack = next;
    pieces = null;
    counting = false;
    amount = usual;
  });

  /// Fills in the calories, which can still be changed.
  Future<void> estimate() async {
    final text = name.text.trim();
    if (text.isEmpty || asking) return;
    FocusScope.of(context).unfocus();
    setState(() {
      asking = true;
      noDish = null;
    });
    Dish? found;
    String? problem;
    try {
      found = await lookUp(context, diary, api, text);
      if (found == null) problem = 'dishUnknown';
    } catch (error) {
      debugPrint('Dish: ${error.runtimeType}');
      problem = 'dishFailed';
    }
    if (!mounted) return;
    setState(() {
      asking = false;
      if (name.text.trim() != text) return; // it is about another dish now
      noDish = problem;
      dish = found;
      if (found != null) {
        count = found.count;
        fill();
      }
    });
    if (found != null) Haptics.answerReady();
  }

  void fill() {
    kcal.text = '${(dish!.kcal * count).round()}';
    guess = true;
  }

  void renamed() => setState(() {
    // The old numbers belong to another dish.
    if (guess) kcal.clear();
    guess = false;
    dish = null;
    noDish = null;
  });

  bool get ready => typing
      ? name.text.trim().isNotEmpty
      : pack != null && (energy == null || amount > 0);

  Future<void> save() async {
    if (saving) return;
    saving = true;
    final now = DateTime.now(), old = widget.meal;
    final date = dateOf(widget.day);
    final measured = typing ? null : energy;
    await diary.store.saveMeal(
      Meal(
        id: old?.id,
        at:
            old?.at ??
            (widget.day == dayOf(now)
                ? now
                : DateTime(
                    date.year,
                    date.month,
                    date.day,
                    _hours[slots.indexOf(slot)],
                  )),
        day: widget.day,
        slot: slot,
        name: typing ? name.text.trim() : old?.name ?? pack!.name,
        kcal: measured?.forAmount(amount) ?? double.tryParse(kcal.text),
        amount: typing
            ? (dish == null ? null : count)
            : measured == null
            ? null
            : amount,
        unit: typing ? dish?.unit : measured?.unit,
        packId: typing ? null : pack!.id,
        guess: typing && guess,
      ),
    );
    Haptics.answerReady();
    if (mounted) Navigator.pop(context);
  }

  Future<void> remove() async {
    await diary.store.deleteMeal(widget.meal!.id!);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => DiaryPage(
    diary: diary,
    title: tr(widget.meal == null ? 'addFood' : 'changeFood'),
    detail: diary.shortDay(widget.day),
    actions: [
      if (widget.meal != null)
        IconButton(
          onPressed: remove,
          tooltip: tr('delete'),
          color: ink,
          icon: const Icon(Icons.delete_outline),
        ),
    ],
    bottom: FilledButton(
      onPressed: ready ? save : null,
      child: Text(
        [
          tr(widget.meal == null ? 'addToDay' : 'save'),
          if (typing)
            if (double.tryParse(kcal.text) case final typed?)
              kcalText(typed)
            else
              ...[]
          else if (energy case final found?)
            kcalText(found.forAmount(amount)),
        ].join(' · '),
        textAlign: TextAlign.center,
      ),
    ),
    children: [
      if (widget.meal == null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(
            spacing: 8,
            children: [
              for (final (key, value) in [
                ('typeIt', true),
                ('fromPack', false),
              ])
                ChoiceChip(
                  label: Text(tr(key)),
                  selected: typing == value,
                  onSelected: (_) {
                    Haptics.choice();
                    setState(() => typing = value);
                  },
                ),
            ],
          ),
        ),
      if (typing) ...typed() else if (pack == null) list() else ...measured(),
      if (typing || pack != null)
        Panel(
          title: tr('when'),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final key in slots)
                  ChoiceChip(
                    label: Text(tr(key)),
                    selected: slot == key,
                    onSelected: (_) {
                      Haptics.choice();
                      setState(() => slot = key);
                    },
                  ),
              ],
            ),
          ],
        ),
    ],
  );

  /// What one of them has, such as "1 × piece · 90 g · 153 kcal".
  String dishLine(Dish found) => [
    '1 × ${tr('u_${found.unit}')}',
    if (found.grams case final grams?) '$grams g',
    kcalText(found.kcal),
  ].join(' · ');

  Widget calories() => Panel(
    title: tr('calories'),
    children: [
      const SizedBox(height: 4),
      TextField(
        controller: kcal,
        onChanged: (_) => setState(() => guess = false),
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(5),
        ],
        decoration: InputDecoration(
          suffixText: 'kcal',
          semanticCounterText: tr('calories'),
        ),
      ),
      const SizedBox(height: 8),
      if (typing && guess)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.auto_awesome, size: 18, color: leaf),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${dishLine(dish!)}\n${tr('dishGuess')}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        )
      else if (dish == null)
        Text(
          tr('caloriesUnsure'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
    ],
  );

  List<Widget> typed() => [
    Panel(
      title: tr('whatFood'),
      children: [
        const SizedBox(height: 4),
        TextField(
          controller: name,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.search,
          onChanged: (_) => renamed(),
          onSubmitted: (_) => unawaited(estimate()),
          decoration: InputDecoration(
            counterText: '',
            hintText: tr('dishHint'),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: name.text.trim().isEmpty || asking
              ? null
              : () => unawaited(estimate()),
          style: FilledButton.styleFrom(
            backgroundColor: mango,
            foregroundColor: ink,
          ),
          icon: asking
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 3),
                )
              : const Icon(Icons.auto_awesome),
          label: Text(tr(asking ? 'dishAsking' : 'dishAsk')),
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: noDish != null,
          child: Text(
            tr(noDish ?? 'dishSent'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
    if (dish case final found?) dishAmount(found),
    calories(),
  ];

  /// Halves of a piece or a bowl, on the same ruler as a pack.
  Widget dishAmount(Dish found) {
    final unit = tr('u_${found.unit}');
    void set(num next) => setState(() {
      count = next.clamp(.5, 20).toDouble();
      fill();
    });
    return Panel(
      title: tr('howMuchHad'),
      children: [
        BigNumber(
          label: tr('howMuchHad'),
          text: shownAmount(count),
          unit: '× $unit',
          rest: '',
          onTyped: set,
        ),
        const SizedBox(height: 8),
        Ruler(
          value: count * 2 - 1,
          steps: count > 10 ? 39 : 19,
          from: 1,
          describe: (at) => '${shownAmount((at + 1) / 2)} × $unit',
          mark: (at) => shownAmount((at + 1) / 2),
          onChanged: (at) => set((at + 1) / 2),
        ),
      ],
    );
  }

  Widget list() => Watch(
    diary: diary,
    load: (store) => store.packs(),
    builder: (context, packs) => packs.isEmpty
        ? Panel(
            children: [
              Text(
                tr('noPacksText'),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: diary.scan,
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text(tr('scanPack')),
              ),
            ],
          )
        : Panel(
            title: tr('whichPack'),
            children: [
              for (final (index, found) in packs.indexed) ...[
                if (index > 0) const Divider(height: 1),
                packLine(diary, found, () => choose(found)),
              ],
            ],
          ),
  );

  List<Widget> measured() {
    final text = Theme.of(context).textTheme;
    final found = energy;
    return [
      Panel(
        children: [
          DiaryLine(
            icon: Icons.inventory_2_outlined,
            title: pack!.name,
            detail: energyLine(diary, pack!.result),
          ),
          if (widget.meal == null && widget.pack == null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => pack = null),
                child: Text(tr('otherPack')),
              ),
            ),
        ],
      ),
      if (found == null) ...[
        NoticeBox(kind: NoticeKind.unclear, text: tr('noEnergyText')),
        calories(),
      ] else ...[
        amountPanel(found),
        Panel(
          title: tr('energy'),
          children: [
            BigFigure(grouped(found.forAmount(amount)), 'kcal', size: 44),
            Text(
              '${tr('calculated')}: ${kcalText(found.kcal)} × '
              '${shownAmount(amount)} ÷ ${shownAmount(found.per)}',
              style: text.bodySmall,
            ),
          ],
        ),
      ],
    ];
  }

  Widget amountPanel(PackEnergy found) {
    final size = found.size;
    final serving = found.unit == 'serving';
    final unit = serving ? tr('servings') : found.unit;
    // Tenths of a serving are finer than anyone measures, so halves it is.
    final step = pieces != null && size != null
        ? size / pieces!
        : serving
        ? .5
        : (size ?? 0) > 2000
        ? 10.0
        : 1.0;
    final most = size ?? (serving ? 10.0 : 1000.0);
    final steps = (most / step).ceil();
    void set(num next) =>
        setState(() => amount = (next * step).clamp(0, most).toDouble());
    String said(int at) => pieces == null
        ? '${shownAmount((at * step).clamp(0, most).toDouble())} $unit'
        : '$at ${tr('pieces')}';
    return Panel(
      title: tr('howMuchHad'),
      children: [
        BigNumber(
          label: tr('howMuchHad'),
          text: pieces == null
              ? shownAmount(amount)
              : '${(amount / step).round()}',
          unit: pieces == null ? unit : tr('pieces'),
          rest: size == null ? '' : '/ ${shownAmount(size)} ${found.unit}',
          onTyped: (number) => set(pieces == null ? number / step : number),
        ),
        const SizedBox(height: 8),
        Ruler(
          value: amount / step,
          steps: steps,
          every: pieces == null && step >= 1 ? step.round() : 1,
          describe: said,
          mark: serving ? (at) => shownAmount(at * step) : null,
          onChanged: set,
        ),
        if (size != null && pieces == null)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              for (final (key, part) in [
                ('quarter_pack', .25),
                ('half_pack', .5),
                ('whole', 1.0),
              ])
                ChoiceChip(
                  label: Text(tr(key)),
                  selected: (amount / size - part).abs() < .001,
                  onSelected: (_) {
                    Haptics.choice();
                    FocusScope.of(context).unfocus();
                    setState(() => amount = size * part);
                  },
                ),
            ],
          ),
        if (size != null)
          counting
              ? Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextField(
                    controller: inPack,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(3),
                    ],
                    decoration: InputDecoration(labelText: tr('piecesInPack')),
                    onChanged: (typed) => setState(() {
                      final number = int.tryParse(typed) ?? 0;
                      pieces = number >= 1 && number <= 200 ? number : null;
                      if (pieces != null) amount = size / pieces!;
                    }),
                  ),
                )
              : TextButton(
                  onPressed: () => setState(() => counting = true),
                  child: Text(tr('countPieces')),
                ),
      ],
    );
  }
}
