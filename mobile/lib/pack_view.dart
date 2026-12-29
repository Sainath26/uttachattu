import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'copy.dart';
import 'haptics.dart';
import 'look.dart';
import 'portion.dart';
import 'profiles.dart';
import 'reminders.dart';
import 'share.dart';

/// The cards of a read label, for a new scan and for a saved one.
mixin PackCards<T extends StatefulWidget> on State<T> {
  String get locale;

  /// The server's reply, or the copy kept on the phone.
  Record? get result;
  List<Person> get people;
  bool get busy;

  /// Whether amounts are shown as printed instead of for the whole pack.
  bool printed = true;

  /// The button that reads one part aloud, where that is possible.
  Widget? listenIcon(String key, Record part) => null;

  /// Whether the server offers something in this language.
  bool offers(String list) => false;

  /// Stops any reading aloud.
  Future<void> stop() async {}

  /// Shows what an ingredient does, where that is possible.
  void Function(Record item)? get onExplain => null;

  /// Works out the amounts for the pack that was chosen. False when it failed.
  Future<bool> choosePack(Record pack) async => true;

  /// Opens the camera for another side of the pack, where that is possible.
  VoidCallback? get onAddSide => null;

  /// The cards of a label, from what matters most to the smallest note.
  List<Widget> labelCards() {
    final all = rows('localizedSections');
    List<Record> only(bool Function(Record row) test) =>
        all.where(test).toList();
    // Allergens come first, because missing them matters most.
    final allergens = only((row) => row['kind'] == 'declaration');
    final glance = only((row) => ['date', 'diet'].contains(row['id']));
    final who = only((row) => row['kind'] == 'who');
    final maker = only((row) => row['kind'] == 'maker');
    final rest = only(
      (row) => !const {
        'declaration',
        'date',
        'diet',
        'who',
        'maker',
      }.contains(row['kind']),
    );
    // A date or mark that was not seen is only a small note, at the end.
    final noDate = all.where((row) => row['id'] == 'date_missing').firstOrNull;
    final noMark = all.where((row) => row['id'] == 'diet_missing').firstOrNull;
    final settled = rows('pendingSections').isEmpty;
    return [
      packSummary(),
      if (settled &&
          rows('packs').isEmpty &&
          (result?['conflicts'] as List? ?? []).isEmpty &&
          rows('nutrients').any(isSugar))
        NoticeBox(
          icon: Icons.shopping_bag_outlined,
          text: tr('packMissing'),
          action: onAddSide == null ? null : tr('add'),
          onAction: busy ? null : onAddSide,
        ),
      if (settled && all.every((row) => row['kind'] != 'declaration'))
        NoticeBox(kind: NoticeKind.unclear, text: tr('unknown')),
      if (settled && nothingFound)
        NoticeBox(
          kind: NoticeKind.unclear,
          text: tr('nothingFound'),
          action: result?['state'] == 'failed' || onAddSide == null
              ? null
              : tr('add'),
          onAction: busy ? null : onAddSide,
        )
      else if (rows('issues').isNotEmpty)
        NoticeBox(kind: NoticeKind.unclear, text: tr(issueText)),
      for (final section in allergens) sectionPanel(section),
      ?familyCheck(),
      if (glance.isNotEmpty) shortFacts(glance),
      if (rows('packs').length == 1 &&
          PortionPanel.lines(rows('packTotals')).isNotEmpty)
        PortionPanel(
          key: ValueKey((packKey, packSize)),
          locale: locale,
          pack: rows('packs').single,
          totals: rows('packTotals'),
        ),
      for (final section in rest) sectionPanel(section),
      nutrition(),
      for (final group in (result?['conflicts'] as List? ?? []))
        Panel(
          icon: Icons.compare_arrows,
          title: tr('conflict'),
          children: [
            for (final fact in (group as List).cast<Record>())
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: onSettle == null
                    ? Text(fact['original'] as String)
                    : OutlinedButton(
                        onPressed: busy ? null : () => onSettle!(fact),
                        child: Text(fact['original'] as String),
                      ),
              ),
          ],
        ),
      for (final section in who)
        WhoPanel(
          title: tr('whoSays'),
          section: section,
          listen: section['playback'] == true
              ? listenIcon('who', {'sectionId': 'who'})
              : null,
        ),
      if (maker.isNotEmpty) shortFacts(maker),
      if (settled && noDate != null)
        NoticeBox(icon: Icons.event_outlined, text: noDate['text'] as String),
      if (settled && noMark != null)
        NoticeBox(icon: Icons.crop_square, text: noMark['text'] as String),
    ];
  }

  /// Tells one pack from the next, so that its portion starts afresh.
  Object? get packKey => null;

  /// Chooses between two readings that disagree, where that is possible.
  void Function(Record fact)? get onSettle => null;

  String tr(String key) => wording(locale, key);

  List<Record> rows(String key) =>
      ((result?[key] as List?) ?? []).cast<Record>();

  bool isMissing(Record row) =>
      const {'date_missing', 'diet_missing'}.contains(row['id']);

  Future<void> remind(DateTime until) async {
    final saved = await showModalBottomSheet<Reminder>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ReminderSheet(locale: locale, until: until),
    );
    if (saved == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr('remindSet').replaceAll('{date}', shortDate(saved.at)),
        ),
      ),
    );
  }

  /// Label facts only. A family profile or a question is never in the picture.
  void shareResult() {
    unawaited(stop());
    final sugar = packSugar;
    final all = rows('localizedSections');
    final kinds = ['declaration', 'date', 'diet', 'ingredients', 'details'];
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => ShareSheet(
          locale: locale,
          headline: sugar == null
              ? null
              : (
                  title: tr(sugar['nutrientId'] as String),
                  amount: '${sugar['displayAmount']} ${sugar['unit']}',
                  basis:
                      '${tr('thisPack')} · ${sugar['quantity']} ${sugar['quantityUnit']}'
                      '${packGuessed ? '\n${tr('packGuessed')}' : ''}',
                ),
          lines: [
            if (all.every((row) => row['kind'] != 'declaration'))
              (title: tr('declaration'), text: tr('unknown'), highlight: true),
            for (final kind in kinds)
              for (final row in all)
                if (row['kind'] == kind && !isMissing(row))
                  (
                    title: tr(kind),
                    text: row['text'] as String,
                    highlight: kind == 'declaration',
                  ),
            if (rows('issues').isNotEmpty)
              (title: tr('original'), text: tr('partial'), highlight: true),
          ],
        ),
      ),
    );
  }

  /// Everything was read, but only after the photo was cleared up.
  String get issueText =>
      rows('issues').every((issue) => issue['code'] == 'hard_to_read')
      ? 'hardPhoto'
      : 'partial';

  Widget factStrip(IconData icon, String words, {bool strong = false}) {
    final style = Theme.of(context).textTheme.bodyLarge;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: strong
          ? const EdgeInsets.all(14)
          : const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: strong ? amber : null,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: strong ? amberInk : soft),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              words,
              style: strong
                  ? style?.copyWith(fontWeight: FontWeight.w600)
                  : style,
            ),
          ),
        ],
      ),
    );
  }

  /// Allergens saved for the family, looked up in the label on this phone.
  /// Nothing about them is sent. It says only what was or was not seen, because
  /// a label that does not name an allergen does not make the food free of it.
  Widget? familyCheck() {
    final cared = people.where((person) => person.allergens.isNotEmpty);
    if (cared.isEmpty || rows('pendingSections').isNotEmpty) return null;
    final seen = {
      for (final row in [...rows('declarations'), ...rows('ingredientItems')])
        ...((row['allergens'] as List?) ?? []).cast<String>(),
    };
    String names(Iterable<String> codes) => codes.map(tr).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final person in cared)
          if (allergensSeen(person.allergens, seen) case final found)
            factStrip(
              Icons.person_outline,
              tr(found.isEmpty ? 'familyUnseen' : 'familySeen')
                  .replaceAll('{name}', person.name)
                  .replaceAll(
                    '{x}',
                    names(found.isEmpty ? person.allergens : found),
                  ),
              strong: found.isNotEmpty,
            ),
      ],
    );
  }

  /// Nothing but plain wording, as on many rice bags, or nothing at all.
  bool get nothingFound =>
      result?['state'] == 'failed' ||
      rows('localizedSections').any((row) => row['kind'] == 'details');

  bool isSugar(Record row) =>
      const {'totalSugars', 'addedSugars'}.contains(row['nutrientId']);

  bool get packGuessed => rows('packs').any((pack) => pack['inferred'] == true);

  Record? get packSugar {
    final sugars = rows('packTotals').where(isSugar);
    return sugars
            .where((line) => line['nutrientId'] == 'totalSugars')
            .firstOrNull ??
        sugars.firstOrNull;
  }

  /// Sugar in the whole pack. Added sugars are part of the total, so the two
  /// are never summed.
  Widget packSummary() {
    final theme = Theme.of(context);
    final sugars = rows('packTotals').where(isSugar).toList();
    final total = sugars
        .where((line) => line['nutrientId'] == 'totalSugars')
        .firstOrNull;
    final added = sugars
        .where((line) => line['nutrientId'] == 'addedSugars')
        .firstOrNull;
    final main = packSugar;
    if (main == null) return const SizedBox.shrink();
    final fact = rows(
      'nutrients',
    ).where((row) => row['id'] == main['id']).firstOrNull;
    final size = '${main['quantity']} ${main['quantityUnit']}';
    String amount(Record line) => '${line['displayAmount']} ${line['unit']}';
    return Panel(
      children: [
        if (packGuessed)
          NoticeBox(kind: NoticeKind.unclear, text: tr('packGuessed')),
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(main['nutrientId'] as String),
                style: theme.textTheme.titleLarge,
              ),
              SizedBox(
                width: double.infinity,
                // The pack size moves to its own line in very large text.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 16,
                  children: [
                    Stamp(
                      done: !busy,
                      child: Text(
                        amount(main),
                        style: theme.textTheme.displayLarge?.copyWith(
                          fontSize: 68,
                          fontWeight: FontWeight.w600,
                          height: 1.1,
                          letterSpacing: -2,
                          color: ink,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        '${tr('thisPack')} · $size',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: soft,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (total != null && added != null)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.only(top: 10),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: ink, width: 2)),
            ),
            child: Text(
              '${tr('ofWhichAdded')}: ${amount(added)}',
              style: theme.textTheme.titleMedium,
            ),
          ),
        if (fact != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${tr('calculated')}: ${fact['amount']} ${fact['unit']} × $size ÷ '
              '${fact['basisQuantity']} ${fact['basisUnit']}',
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  /// The pack size to show beside the sugar question, when there is only one.
  String? get packSize {
    final packs = rows('packs');
    if (packs.length != 1) return null;
    return '${packs.single['quantity']} ${packs.single['unit']}';
  }

  IconData iconFor(Object? kind) => switch (kind) {
    'declaration' => Icons.campaign_outlined,
    'details' => Icons.inventory_2_outlined,
    'date' => Icons.event_outlined,
    'diet' => Icons.crop_square,
    'maker' => Icons.factory_outlined,
    _ => Icons.format_list_bulleted,
  };

  Widget? listenTo(Record section) => section['playback'] == true
      ? listenIcon(section['id'] as String, {'sectionId': section['id']})
      : null;

  Widget? keptInEnglish(Record section) =>
      (section['untranslated'] as List? ?? []).isEmpty
      ? null
      : Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            tr('englishKept'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        );

  /// One-line facts, such as the date and the vegetarian mark, on one card.
  Widget shortFacts(List<Record> sections) => Panel(
    children: [
      for (final (index, section) in sections.indexed) ...[
        if (index > 0) const Divider(height: 25),
        PanelTitle(
          icon: iconFor(section['kind']),
          title: tr(section['kind'] as String),
          trailing: listenTo(section),
        ),
        Text(
          section['text'] as String,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        ?keptInEnglish(section),
        ?remindButton(section),
      ],
    ],
  );

  /// Only for a date that is far enough ahead to be reminded of.
  Widget? remindButton(Record section) {
    final until = DateTime.tryParse(section['until'] as String? ?? '');
    if (until == null || Reminders.open(until, DateTime.now()).isEmpty) {
      return null;
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => unawaited(remind(until)),
        icon: const Icon(Icons.notifications_outlined),
        label: Text(tr('remind')),
      ),
    );
  }

  Widget sectionPanel(Record section) {
    final theme = Theme.of(context);
    final explained = [
      if (section['kind'] == 'ingredients' && onExplain != null)
        for (final item in rows('ingredientItems'))
          if (item['explained'] == true && item['factId'] == section['id'])
            item,
    ];
    return Panel(
      highlight: section['kind'] == 'declaration',
      icon: iconFor(section['kind']),
      title: tr(section['kind'] as String),
      trailing: listenTo(section),
      children: [
        Text(
          section['text'] as String,
          style: section['kind'] == 'declaration'
              ? theme.textTheme.titleLarge
              : theme.textTheme.bodyLarge?.copyWith(height: 1.5),
        ),
        ?keptInEnglish(section),
        if (explained.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(tr('tapIngredient'), style: theme.textTheme.bodySmall),
          Wrap(
            spacing: 8,
            children: [
              for (final item in explained)
                ActionChip(
                  avatar: const Icon(Icons.info_outline, size: 18),
                  label: Text(itemName(item)),
                  onPressed: busy ? null : () => onExplain!(item),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget nutrition() {
    final nutrients = mainRows(rows('nutrients'));
    if (nutrients.isEmpty) return const SizedBox.shrink();
    final totals = rows('derived');
    final lines = [
      for (final fact in nutrients)
        (
          fact: fact,
          total: printed
              ? null
              : totals.where((line) => line['id'] == fact['id']).firstOrNull,
        ),
    ];
    final amounts = {for (final line in lines) basis(line.fact, line.total)};
    // The amount is printed once when every row shares it.
    final shared = amounts.length == 1 ? amounts.single : null;
    return Panel(
      icon: Icons.table_chart_outlined,
      title: tr('nutrition'),
      trailing: offers('speechLocales')
          ? listenIcon('nutrition', {
              'sectionId': 'nutrition',
              if (!printed && totals.isNotEmpty) ...{
                'quantity': totals.first['quantity'],
                'unit': totals.first['quantityUnit'],
              },
            })
          : null,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: Text(tr('printed')),
              selected: printed,
              onSelected: busy
                  ? null
                  : (_) {
                      Haptics.choice();
                      unawaited(stop());
                      setState(() => printed = true);
                    },
            ),
            for (final pack in rows('packs'))
              ChoiceChip(
                label: Text(
                  [tr('whole'), '·', pack['quantity'], pack['unit']].join(' '),
                ),
                selected:
                    !printed &&
                    totals.any(
                      (line) =>
                          line['quantity'] == pack['quantity'] &&
                          line['quantityUnit'] == pack['unit'],
                    ),
                onSelected: busy
                    ? null
                    : (_) async {
                        Haptics.choice();
                        if (await choosePack(pack) && mounted) {
                          setState(() => printed = false);
                        }
                      },
              ),
          ],
        ),
        const SizedBox(height: 10),
        // Ruled like the table on a pack.
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: ink, width: 2),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (shared != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: ink, width: 2)),
                  ),
                  child: Text(
                    shared,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
              for (final (index, line) in lines.indexed) ...[
                if (index > 0) const Divider(height: 1),
                nutrient(
                  line.fact,
                  line.total,
                  showBasis: shared == null,
                  part: index > 0 && isPart(nutrients, index),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// What an amount refers to, such as "As printed · 100 ml".
  String basis(Record fact, Record? total) => [
    tr(total == null ? 'printed' : 'calculated'),
    '·',
    if (total == null && fact['basisKind'] == 'serve') tr('serving'),
    ?(total?['quantity'] ?? fact['basisQuantity']),
    ?(total?['quantityUnit'] ?? fact['basisUnit']),
  ].join(' ');

  /// Set in under the amount it is part of, as on a pack.
  bool isPart(List<Record> rows, int index) =>
      switch (rows[index]['nutrientId']) {
        'addedSugars' => rows[index - 1]['nutrientId'] == 'totalSugars',
        'saturatedFat' || 'transFat' => const {
          'fat',
          'saturatedFat',
          'transFat',
        }.contains(rows[index - 1]['nutrientId']),
        _ => false,
      };

  Widget nutrient(
    Record fact,
    Record? total, {
    required bool showBasis,
    required bool part,
  }) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: EdgeInsets.fromLTRB(part ? 28 : 12, 9, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(fact['nutrientId'] as String),
                    style: theme.textTheme.bodyLarge,
                  ),
                  if (showBasis)
                    Text(basis(fact, total), style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              [
                total?['displayAmount'] ?? printedAmount(fact),
                fact['unit'],
              ].join(' '),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String itemName(Record item) =>
      (item['translation'] ?? item['text']) as String;
}

/// The amount with its < or ≤ sign, as it is on the label.
String printedAmount(Record fact) {
  final mark = switch (fact['comparison']) {
    'lessThan' => '<',
    'atMost' => '≤',
    _ => '',
  };
  return '$mark${fact['amount']}';
}

/// One row per nutrient. Per 100 g or ml is shown when printed, and the
/// serving column stays under the original label.
List<Record> mainRows(List<Record> facts) {
  final chosen = <String, Record>{};
  int rank(Record fact) =>
      (fact['basisKind'] == 'serve' ? 2 : 0) + (fact['unit'] == 'kJ' ? 1 : 0);
  for (final fact in facts) {
    final key = fact['nutrientId'] as String;
    final current = chosen[key];
    if (current == null || rank(fact) < rank(current)) chosen[key] = fact;
  }
  return chosen.values.toList();
}

/// What WHO publishes about the ingredients, in three groups of our own. The
/// colours only tell the groups apart, so none is red or green.
class WhoPanel extends StatelessWidget {
  const WhoPanel({
    super.key,
    required this.title,
    required this.section,
    this.listen,
  });
  final String title;
  final Record section;
  final Widget? listen;

  static const colours = {
    'A': Color(0xff1f5f8b),
    'B': Color(0xff6a4a8c),
    'C': Color(0xff7a4f1d),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Panel(
      icon: Icons.public,
      title: title,
      trailing: listen,
      children: [
        Text(section['about'] as String, style: theme.textTheme.bodySmall),
        for (final part in (section['groups'] as List).cast<Record>()) ...[
          const SizedBox(height: 14),
          MergeSemantics(
            child: Row(
              children: [
                Container(
                  constraints: const BoxConstraints(minWidth: 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colours[part['group']],
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    part['group'] as String,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    part['title'] as String,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final row in (part['rows'] as List).cast<Record>())
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.fromLTRB(12, 2, 0, 2),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: colours[part['group']]!, width: 4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row['name'] as String, style: theme.textTheme.bodyLarge),
                  if ((row['note'] as String).isNotEmpty)
                    Text(
                      row['note'] as String,
                      style: theme.textTheme.bodyMedium,
                    ),
                  Text(
                    row['title'] as String,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
        ],
        if ((section['rest'] as String).isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(section['rest'] as String, style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }
}
