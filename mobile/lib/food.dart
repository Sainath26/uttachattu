import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'diary_look.dart';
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
  late bool typing = widget.meal != null && widget.pack == null;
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
    super.dispose();
  }

  void choose(SavedPack next) => setState(() {
    pack = next;
    pieces = null;
    counting = false;
    amount = usual;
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
        amount: measured == null ? null : amount,
        unit: measured?.unit,
        packId: typing ? null : pack!.id,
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
          if (!typing)
            if (energy case final found?) kcalText(found.forAmount(amount)),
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
                ('fromPack', false),
                ('typeIt', true),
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

  Widget calories() => Panel(
    title: tr('calories'),
    children: [
      const SizedBox(height: 4),
      TextField(
        controller: kcal,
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
      Text(tr('caloriesUnsure'), style: Theme.of(context).textTheme.bodySmall),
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
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(counterText: ''),
        ),
      ],
    ),
    calories(),
  ];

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
