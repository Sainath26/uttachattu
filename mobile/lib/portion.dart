import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'copy.dart';
import 'haptics.dart';
import 'look.dart';

/// The backend's rounding: two decimals, half up. A printed "less than" stays
/// one, and is rounded up so that it is never too low.
String shownAmount(double value, [Object? comparison]) {
  String plain(int hundredths) {
    final text = (hundredths / 100).toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  if (comparison != null) {
    final mark = comparison == 'lessThan' ? '<' : '≤';
    return '$mark${plain((value * 100 - 1e-6).ceil())}';
  }
  final hundredths = (value * 100 + 1e-6).round();
  return value > 0 && hundredths == 0 ? '<0.01' : plain(hundredths);
}

/// What part of a pack holds, scaled on the phone from the whole-pack totals.
/// It states amounts only, and never whether they are a lot.
class PortionPanel extends StatefulWidget {
  const PortionPanel({
    super.key,
    required this.locale,
    required this.pack,
    required this.totals,
  });
  final String locale;
  final Record pack;
  final List<Record> totals;

  static const _order = ['totalSugars', 'addedSugars', 'energy', 'sodium'];

  /// One line for each amount shown, without a second line for kilojoules.
  static List<Record> lines(List<Record> totals) => [
    for (final id in _order)
      ?totals
          .where((line) => line['nutrientId'] == id && line['unit'] != 'kJ')
          .firstOrNull,
  ];

  @override
  State<PortionPanel> createState() => _PortionPanelState();
}

class _PortionPanelState extends State<PortionPanel> {
  final typed = TextEditingController();
  bool counting = false;
  int? pieces;
  double share = .5;

  String tr(String key) => wording(widget.locale, key);
  double get size => double.parse(widget.pack['quantity'] as String);
  String get unit => widget.pack['unit'] as String;

  /// Small enough steps for a large bag. Every choice still allows a quarter.
  int get steps => pieces ?? (size >= 500 ? 100 : 20);

  @override
  void dispose() {
    typed.dispose();
    super.dispose();
  }

  void count(String text) {
    final number = int.tryParse(text) ?? 0;
    setState(() {
      pieces = number >= 1 && number <= 200 ? number : null;
      share = (share * steps).round().clamp(1, steps) / steps;
    });
  }

  String get amount {
    final weight = '${shownAmount(size * share)} $unit';
    final number = pieces;
    if (number == null) return '$weight / ${shownAmount(size)} $unit';
    return '${(share * number).round()} / $number ${tr('pieces')} · $weight';
  }

  double total(Record line) => double.parse(
    (line['amount'] ?? line['displayAmount'] as String).toString().replaceAll(
      RegExp('[<≤]'),
      '',
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = PortionPanel.lines(widget.totals);
    return Panel(
      icon: Icons.pie_chart_outline,
      title: tr('howMuch'),
      children: [
        Text(amount, style: theme.textTheme.titleLarge),
        Slider(
          value: share,
          divisions: steps,
          semanticFormatterCallback: (_) => amount,
          onChanged: (value) {
            // One tick for each piece. By weight there would be too many.
            if (pieces != null) Haptics.choice();
            setState(() => share = value);
          },
        ),
        if (pieces == null)
          Wrap(
            spacing: 8,
            children: [
              for (final (key, part) in [
                ('quarter_pack', .25),
                ('half_pack', .5),
                ('whole', 1.0),
              ])
                ChoiceChip(
                  label: Text(tr(key)),
                  selected: (share - part).abs() < .001,
                  onSelected: (_) {
                    Haptics.choice();
                    setState(() => share = part);
                  },
                ),
            ],
          ),
        const SizedBox(height: 8),
        for (final (index, line) in lines.indexed) ...[
          if (index > 0) const Divider(height: 1),
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              // The amount moves to its own line in very large text.
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text(
                    tr(line['nutrientId'] as String),
                    style: theme.textTheme.bodyLarge,
                  ),
                  Text(
                    '${shownAmount(total(line) * share, line['comparison'])} '
                    '${line['unit']}',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        Text(tr('calculated'), style: theme.textTheme.bodySmall),
        if (counting) ...[
          const SizedBox(height: 12),
          TextField(
            controller: typed,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
            ],
            decoration: InputDecoration(labelText: tr('piecesInPack')),
            onChanged: count,
          ),
          const SizedBox(height: 6),
          Text(tr('piecesHelp'), style: theme.textTheme.bodySmall),
        ] else
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => counting = true),
              icon: const Icon(Icons.cookie_outlined),
              label: Text(tr('countPieces')),
            ),
          ),
      ],
    );
  }
}
