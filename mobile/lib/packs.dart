import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'diary_look.dart';
import 'energy.dart';
import 'food.dart';
import 'look.dart';
import 'pack_view.dart';
import 'portion.dart';
import 'profiles.dart';
import 'store.dart';

final _packedBy = RegExp(
  r'^.*?\b(?:made|mfd|mfg|manufactured|packed|pkd|marketed|mktd|produced|imported|distributed)\b\.?'
  r'(?:\s*(?:&|and|/|,)\s*\w+\.?)*\s*(?:by|for)\b\s*[:\-–]*\s*',
  caseSensitive: false,
);

/// A label rarely says the food's name in a way that can be relied on. So the
/// first name is the maker or the first ingredient, and it can be changed.
String packName(Record result, String otherwise) {
  String cut(String text) {
    final line = text.trim().split('\n').first.trim();
    return line.length > 40 ? '${line.substring(0, 39).trimRight()}…' : line;
  }

  final sections = ((result['localizedSections'] as List?) ?? [])
      .cast<Record>();
  final maker = sections.where((row) => row['kind'] == 'maker').firstOrNull;
  if (maker != null) {
    for (final line in '${maker['text']}'.split('\n')) {
      final name = cut(
        line.replaceFirst(_packedBy, ''),
      ).split(RegExp(r',|\s[-–]\s')).first.trim();
      // "Packed by:" stands alone on many packs, with the name underneath.
      final only = RegExp(
        r'^[\w\s&/.]*\b(?:by|for)\b\W*$',
        caseSensitive: false,
      );
      if (name.length > 2 && !only.hasMatch(name)) return name;
    }
  }
  final item = ((result['ingredientItems'] as List?) ?? [])
      .cast<Record>()
      .firstOrNull;
  final first = cut('${item?['translation'] ?? item?['text'] ?? ''}');
  return first.isEmpty ? otherwise : first;
}

/// The energy as printed, such as "40 kcal per 100 ml".
String energyLine(Diary diary, Record result) {
  final energy = PackEnergy.of(result);
  if (energy == null) return diary.tr('noEnergy');
  final amount = energy.unit == 'serving'
      ? diary.tr('serving')
      : '${shownAmount(energy.per)} ${energy.unit}';
  return '${kcalText(energy.kcal)} / $amount';
}

DiaryLine packLine(
  Diary diary,
  SavedPack pack,
  VoidCallback onTap,
) => DiaryLine(
  icon: Icons.inventory_2_outlined,
  title: pack.name,
  detail:
      '${diary.shortDay(dayOf(pack.at))} · ${energyLine(diary, pack.result)}',
  onTap: onTap,
);

Future<void> openPack(BuildContext context, Diary diary, int id) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PackPage(diary: diary, id: id),
      ),
    );

/// Everything scanned before, on this phone.
class PacksPage extends StatefulWidget {
  const PacksPage({super.key, required this.diary, required this.actions});
  final Diary diary;
  final List<Widget> actions;

  @override
  State<PacksPage> createState() => _PacksPageState();
}

class _PacksPageState extends State<PacksPage> {
  String search = '';

  @override
  Widget build(BuildContext context) {
    final diary = widget.diary, tr = diary.tr;
    final text = Theme.of(context).textTheme;
    return DiaryPage(
      diary: diary,
      back: false,
      title: tr('packs'),
      detail: tr('packsWhere'),
      actions: widget.actions,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            onChanged: (words) => setState(() => search = words),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: tr('searchPacks'),
              prefixIcon: const Icon(Icons.search),
            ),
          ),
        ),
        Watch(
          diary: diary,
          of: search,
          load: (store) => store.packs(search: search),
          builder: (context, packs) => packs.isEmpty
              ? search.trim().isEmpty
                    ? Panel(
                        children: [
                          Text(tr('noPacks'), style: text.titleLarge),
                          const SizedBox(height: 4),
                          Text(tr('noPacksText'), style: text.bodyLarge),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: diary.scan,
                            icon: const Icon(Icons.photo_camera_outlined),
                            label: Text(tr('scanPack')),
                          ),
                        ],
                      )
                    : NoticeBox(icon: Icons.search_off, text: tr('notFound'))
              : Panel(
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
                ),
        ),
      ],
    );
  }
}

/// A saved label, with the same cards as a new scan. It needs no internet.
class PackPage extends StatelessWidget {
  const PackPage({super.key, required this.diary, required this.id});
  final Diary diary;
  final int id;

  @override
  Widget build(BuildContext context) => Watch<SavedPack?>(
    diary: diary,
    of: id,
    load: (store) => store.pack(id),
    builder: (context, pack) => pack == null
        ? DiaryPage(diary: diary, title: diary.tr('packs'), children: const [])
        : _SavedLabel(diary: diary, pack: pack),
  );
}

class _SavedLabel extends StatefulWidget {
  const _SavedLabel({required this.diary, required this.pack});
  final Diary diary;
  final SavedPack pack;

  @override
  State<_SavedLabel> createState() => _SavedLabelState();
}

class _SavedLabelState extends State<_SavedLabel> with PackCards<_SavedLabel> {
  @override
  List<Person> people = [];
  @override
  late Record result = withTotals();

  /// The cards stay in the language that the label was read in.
  @override
  String get locale => widget.pack.locale;
  @override
  bool get busy => false;

  /// The whole-pack amounts were saved, so nothing has to be worked out again.
  Record withTotals() => {
    ...widget.pack.result,
    'derived': widget.pack.result['packTotals'] ?? <Object>[],
    'pendingSections': <Object>[],
  };

  @override
  void initState() {
    super.initState();
    unawaited(
      People.load().then((found) {
        if (mounted) setState(() => people = found);
      }),
    );
  }

  @override
  void didUpdateWidget(_SavedLabel old) {
    super.didUpdateWidget(old);
    result = withTotals();
  }

  Future<void> rename() async {
    final name = await askName(context, widget.diary, widget.pack.name);
    if (name != null) await widget.diary.store.renamePack(widget.pack.id, name);
  }

  Future<void> remove() async {
    final diary = widget.diary;
    if (!await askToDelete(
      context,
      diary,
      diary.tr('deletePack'),
      diary.tr('deletePackText'),
    )) {
      return;
    }
    if (mounted) Navigator.pop(context);
    await diary.store.deletePack(widget.pack.id);
  }

  @override
  Widget build(BuildContext context) {
    final diary = widget.diary;
    final text = Theme.of(context).textTheme;
    return DiaryPage(
      diary: diary,
      title: widget.pack.name,
      detail: diary.say('scannedOn', {
        'date': diary.shortDay(dayOf(widget.pack.at)),
      }),
      actions: [
        IconButton(
          onPressed: rename,
          tooltip: diary.tr('rename'),
          color: ink,
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          onPressed: shareResult,
          tooltip: diary.tr('share'),
          color: ink,
          icon: const Icon(Icons.share_outlined),
        ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FilledButton.icon(
            onPressed: () =>
                unawaited(openFood(context, diary, pack: widget.pack)),
            style: FilledButton.styleFrom(
              backgroundColor: mango,
              foregroundColor: ink,
            ),
            icon: const Icon(Icons.restaurant),
            label: Text(diary.tr('hadThis')),
          ),
        ),
        ...labelCards(),
        NoticeBox(icon: Icons.history, text: diary.tr('oldLabel')),
        OutlinedButton.icon(
          onPressed: diary.scan,
          icon: const Icon(Icons.photo_camera_outlined),
          label: Text(diary.tr('scanAgain')),
        ),
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: remove,
          icon: const Icon(Icons.delete_outline),
          label: Text(diary.tr('deletePack')),
        ),
        Text(
          diary.tr('textOnly'),
          textAlign: TextAlign.center,
          style: text.bodySmall,
        ),
      ],
    );
  }
}
