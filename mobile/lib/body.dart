import 'package:material_ui/material_ui.dart';

import 'diary_look.dart';
import 'energy.dart';
import 'haptics.dart';
import 'look.dart';
import 'ruler.dart';

/// Height, weight and age, used only to estimate calories on this phone.
class BodyPage extends StatefulWidget {
  const BodyPage({super.key, required this.diary, this.now});
  final Diary diary;

  /// The profile so far. Saving another keeps the old one for past days.
  final Body? now;

  @override
  State<BodyPage> createState() => _BodyPageState();
}

class _BodyPageState extends State<BodyPage> {
  final year = DateTime.now().year;
  late bool? male = widget.now?.male;
  late int age = widget.now == null ? 30 : widget.now!.ageIn(year);
  late int cm = widget.now?.cm ?? 165;
  late int kg = widget.now?.kg.round() ?? 65;

  /// Only what was really chosen is saved, so a weight nobody touched cannot
  /// look like one.
  late bool touched = widget.now != null;

  String tr(String key) => widget.diary.tr(key);

  Body? get body => male == null
      ? null
      : Body(
          male: male!,
          born: year - age,
          cm: cm,
          kg: kg.toDouble(),
          from: dayOf(DateTime.now()),
        );

  Future<void> save() async {
    await widget.diary.store.saveBody(body!);
    Haptics.answerReady();
    if (mounted) Navigator.pop(context);
  }

  Widget amount(
    String name,
    String unit,
    int value,
    int low,
    int high,
    void Function(int value) set,
  ) {
    void choose(int next) => setState(() {
      touched = true;
      set(next.clamp(low, high));
    });
    return Panel(
      title: name,
      children: [
        BigNumber(
          label: name,
          text: '$value',
          unit: unit,
          rest: '',
          // A number still being typed, such as the 1 of 170, is left alone.
          onTyped: (number) {
            if (number >= low) choose(number);
          },
        ),
        Ruler(
          value: (value - low).toDouble(),
          steps: high - low,
          from: low,
          describe: (step) => '${low + step} $unit',
          onChanged: (step) => choose(low + step),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final now = body;
    return DiaryPage(
      diary: widget.diary,
      title: tr('aboutYou'),
      detail: tr('aboutYouWhy'),
      bottom: FilledButton(
        onPressed: now == null || !touched ? null : save,
        child: Text(tr('save')),
      ),
      children: [
        Panel(
          title: tr('formulaAs'),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final (key, value) in [('male', true), ('female', false)])
                  ChoiceChip(
                    label: Text(tr(key)),
                    selected: male == value,
                    onSelected: (_) {
                      Haptics.choice();
                      setState(() => male = value);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(tr('formulaTwo'), style: text.bodySmall),
          ],
        ),
        amount(tr('age'), tr('years'), age, 10, 100, (next) => age = next),
        amount(tr('height'), 'cm', cm, 100, 220, (next) => cm = next),
        amount(tr('weight'), 'kg', kg, 25, 200, (next) => kg = next),
        if (age < 18)
          NoticeBox(text: tr('under18'))
        else if (now != null)
          Semantics(
            liveRegion: true,
            child: NoticeBox(
              icon: Icons.bedtime_outlined,
              text: widget.diary.say('restUses', {
                'n': grouped(now.restOn(now.from)),
              }),
            ),
          ),
        Text(tr('formulaNote'), style: text.bodySmall),
      ],
    );
  }
}
