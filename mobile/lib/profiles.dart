import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'copy.dart';
import 'haptics.dart';

const conditionCodes = ['diabetes', 'high_blood_pressure'];
const allergenCodes = [
  'a_milk',
  'a_peanut',
  'a_tree_nut',
  'a_nut_unspecified',
  'a_soy',
  'a_gluten',
  'a_egg',
  'a_fish',
  'a_crustacean',
  'a_sulphite',
];
const maxPeople = 6;

class Person {
  const Person({
    required this.id,
    required this.name,
    this.conditions = const [],
    this.allergens = const [],
  });

  factory Person.fromJson(Record json) => Person(
    id: json['id'] as String,
    name: json['name'] as String,
    conditions: (json['conditions'] as List).cast<String>(),
    allergens: (json['allergens'] as List).cast<String>(),
  );

  final String id;
  final String name;
  final List<String> conditions;
  final List<String> allergens;

  /// The only part of a profile that leaves the phone.
  Record get codes => {'conditions': conditions, 'allergens': allergens};

  Record get saved => {'id': id, 'name': name, ...codes};
}

/// Which of a person's allergens the label names. "Nuts" with no kind given
/// counts for peanuts and tree nuts, and the other way round.
List<String> allergensSeen(List<String> cared, Set<String> seen) {
  const kinds = {'a_peanut', 'a_tree_nut'};
  const anyNut = 'a_nut_unspecified';
  return <String>{
    for (final code in cared)
      if (seen.contains(code))
        code
      else if (kinds.contains(code) && seen.contains(anyNut))
        anyNut
      else if (code == anyNut)
        ...kinds.where(seen.contains),
  }.toList();
}

class People {
  static const key = 'people';

  static Future<List<Person>> load() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final list = jsonDecode(prefs.getString(key) ?? '[]') as List;
      return [for (final item in list) Person.fromJson(item as Record)];
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<Person> people) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode([for (final person in people) person.saved]),
    );
  }
}

/// Choose, add or edit a person. [onSelect] gets null for "nobody".
class PeopleSheet extends StatefulWidget {
  const PeopleSheet({
    super.key,
    required this.locale,
    required this.selected,
    required this.onSelect,
  });
  final String locale;
  final Person? selected;
  final void Function(Person?) onSelect;

  @override
  State<PeopleSheet> createState() => _PeopleSheetState();
}

class _PeopleSheetState extends State<PeopleSheet> {
  List<Person>? people;
  bool editing = false;
  String? editId;
  final name = TextEditingController();
  Set<String> conditions = {};
  Set<String> allergens = {};

  String tr(String key) => wording(widget.locale, key);

  @override
  void initState() {
    super.initState();
    People.load().then((found) {
      if (mounted) setState(() => people = found);
    });
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void open(Person? person) => setState(() {
    editing = true;
    editId = person?.id;
    name.text = person?.name ?? '';
    conditions = {...?person?.conditions};
    allergens = {...?person?.allergens};
  });

  void choose(Person? person) {
    widget.onSelect(person);
    Navigator.pop(context);
  }

  Future<void> save() async {
    final person = Person(
      id: editId ?? newRequestId(),
      name: name.text.trim(),
      conditions: conditionCodes.where(conditions.contains).toList(),
      allergens: allergenCodes.where(allergens.contains).toList(),
    );
    final next = [
      for (final old in people!) old.id == person.id ? person : old,
      if (editId == null) person,
    ];
    await People.save(next);
    if (mounted) choose(person);
  }

  Future<void> remove() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('deleteAsk')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('delete')),
          ),
        ],
      ),
    );
    if (sure != true) return;
    final next = [
      for (final person in people!)
        if (person.id != editId) person,
    ];
    await People.save(next);
    if (!mounted) return;
    if (widget.selected?.id == editId) widget.onSelect(null);
    setState(() {
      people = next;
      editing = false;
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        12 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: people == null
            ? const LinearProgressIndicator()
            : editing
            ? form()
            : list(),
      ),
    ),
  );

  Widget list() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(tr('who'), style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const CircleAvatar(child: Icon(Icons.groups_outlined)),
        title: Text(tr('nobody')),
        selected: widget.selected == null,
        trailing: widget.selected == null ? const Icon(Icons.check) : null,
        onTap: () => choose(null),
      ),
      for (final person in people!)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            child: Icon(
              widget.selected?.id == person.id
                  ? Icons.check
                  : Icons.person_outline,
            ),
          ),
          title: Text(person.name),
          subtitle: Text(
            [...person.conditions, ...person.allergens].map(tr).join(' · '),
          ),
          selected: widget.selected?.id == person.id,
          onTap: () => choose(person),
          trailing: IconButton(
            tooltip: '${tr('edit')}: ${person.name}',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => open(person),
          ),
        ),
      if (people!.length < maxPeople)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => open(null),
            icon: const Icon(Icons.add),
            label: Text(tr('addPerson')),
          ),
        ),
      Text(tr('localOnly'), style: Theme.of(context).textTheme.bodySmall),
    ],
  );

  Widget choices(String title, List<String> codes, Set<String> chosen) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr(title), style: Theme.of(context).textTheme.titleMedium),
          Wrap(
            spacing: 8,
            children: [
              for (final code in codes)
                FilterChip(
                  label: Text(tr(code)),
                  selected: chosen.contains(code),
                  onSelected: (on) {
                    Haptics.choice();
                    setState(() => on ? chosen.add(code) : chosen.remove(code));
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      );

  Widget form() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      TextField(
        controller: name,
        maxLength: 20,
        decoration: InputDecoration(labelText: tr('personName')),
        onChanged: (_) => setState(() {}),
      ),
      choices('conditions', conditionCodes, conditions),
      choices('allergies', allergenCodes, allergens),
      Text(tr('localOnly'), style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          FilledButton(
            onPressed: name.text.trim().isEmpty ? null : save,
            child: Text(tr('save')),
          ),
          TextButton(
            onPressed: () => setState(() => editing = false),
            child: Text(tr('cancel')),
          ),
          if (editId != null)
            TextButton(onPressed: remove, child: Text(tr('delete'))),
        ],
      ),
    ],
  );
}
