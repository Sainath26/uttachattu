import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'haptics.dart';
import 'look.dart';

String shortDate(DateTime day) =>
    '${'${day.day}'.padLeft(2, '0')}/${'${day.month}'.padLeft(2, '0')}/${day.year}';

/// A note this phone shows before a date read from a label. Android keeps it,
/// so it arrives with the app closed. Nothing is sent to the backend.
class Reminder {
  const Reminder({
    required this.id,
    required this.title,
    required this.body,
    required this.at,
  });
  final int id;
  final String title;
  final String body;
  final DateTime at;
}

abstract final class Reminders {
  static const _host = MethodChannel('uttachathu/host');
  static const choices = [1, 3, 7];

  /// Nine in the morning, some days before the date.
  static DateTime time(DateTime until, int days) =>
      DateTime(until.year, until.month, until.day - days, 9);

  /// The choices that are still ahead.
  static List<int> open(DateTime until, DateTime now) => [
    for (final days in choices)
      if (time(until, days).isAfter(now)) days,
  ];

  /// Asks Android for permission if that is still needed.
  static Future<bool> allowed() async =>
      await _host.invokeMethod<bool>('allowNotifications') ?? false;

  static Future<void> add(Reminder reminder) =>
      _host.invokeMethod<void>('addReminder', {
        'id': reminder.id,
        'title': reminder.title,
        'body': reminder.body,
        'at': reminder.at.millisecondsSinceEpoch,
      });

  static Future<void> remove(int id) =>
      _host.invokeMethod<void>('removeReminder', {'id': id});

  static Future<List<Reminder>> all() async {
    try {
      final saved = await _host.invokeListMethod<Map<Object?, Object?>>(
        'reminders',
      );
      return [
        for (final entry in saved ?? const <Map<Object?, Object?>>[])
          Reminder(
            id: entry['id']! as int,
            title: entry['title']! as String,
            body: entry['body']! as String,
            at: DateTime.fromMillisecondsSinceEpoch(entry['at']! as int),
          ),
      ]..sort((a, b) => a.at.compareTo(b.at));
    } catch (_) {
      return [];
    }
  }

  static Future<void> openSettings() =>
      _host.invokeMethod<void>('openSettings');
}

/// Chooses when to be reminded. Closes with the reminder once it is saved.
class ReminderSheet extends StatefulWidget {
  const ReminderSheet({super.key, required this.locale, required this.until});
  final String locale;
  final DateTime until;

  @override
  State<ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends State<ReminderSheet> {
  final name = TextEditingController();
  late final open = Reminders.open(widget.until, DateTime.now());
  late int days = open.contains(3) ? 3 : open.last;
  String? problem;
  bool saving = false;

  String tr(String key) => wording(widget.locale, key);

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> save() async {
    setState(() {
      saving = true;
      problem = null;
    });
    try {
      if (!await Reminders.allowed()) {
        if (mounted) setState(() => problem = 'remindRefused');
        return;
      }
      final typed = name.text.trim();
      final reminder = Reminder(
        id: DateTime.now().millisecondsSinceEpoch ~/ 1000 & 0x7fffffff,
        title: typed.isEmpty ? tr('remindPack') : typed,
        body: tr('remindBody').replaceAll('{date}', shortDate(widget.until)),
        at: Reminders.time(widget.until, days),
      );
      await Reminders.add(reminder);
      if (mounted) Navigator.pop(context, reminder);
    } catch (_) {
      if (mounted) setState(() => problem = 'error');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('remind'), style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              tr('remindCheck').replaceAll('{date}', shortDate(widget.until)),
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              children: [
                for (final choice in open)
                  ChoiceChip(
                    label: Text(
                      choice == 1
                          ? tr('dayBefore')
                          : tr('daysBefore').replaceAll('{n}', '$choice'),
                    ),
                    selected: days == choice,
                    onSelected: (_) {
                      Haptics.choice();
                      setState(() => days = choice);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: name,
              maxLength: 40,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: tr('remindName')),
            ),
            Text(tr('remindLocal'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 14),
            if (problem case final code?)
              NoticeBox(
                kind: NoticeKind.problem,
                text: tr(code),
                action: code == 'remindRefused' ? tr('openSettings') : null,
                onAction: Reminders.openSettings,
              ),
            FilledButton(
              onPressed: saving ? null : save,
              child: Text(tr('remindSave')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reminders still to come, each with a button to delete it.
class ReminderList extends StatefulWidget {
  const ReminderList({super.key, required this.locale, required this.saved});
  final String locale;
  final List<Reminder> saved;

  @override
  State<ReminderList> createState() => _ReminderListState();
}

class _ReminderListState extends State<ReminderList> {
  late final left = [...widget.saved];

  Future<void> remove(Reminder reminder) async {
    await Reminders.remove(reminder.id);
    if (!mounted) return;
    setState(() => left.remove(reminder));
    if (left.isEmpty) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              wording(widget.locale, 'remindList'),
              style: theme.textTheme.titleLarge,
            ),
            for (final reminder in left)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.notifications_outlined),
                title: Text(reminder.title),
                subtitle: Text('${shortDate(reminder.at)}\n${reminder.body}'),
                trailing: IconButton(
                  tooltip: wording(widget.locale, 'delete'),
                  onPressed: () => remove(reminder),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
