import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'diary_look.dart';
import 'energy.dart';
import 'language.dart';
import 'look.dart';
import 'profiles.dart';
import 'quick.dart';
import 'reminders.dart';
import 'route_map.dart';
import 'today.dart';

Future<void> showFamily(BuildContext context, Diary diary) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          PeopleSheet(locale: diary.locale, selected: null, onSelect: (_) {}),
    );

Future<void> showQuick(BuildContext context, Diary diary) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => QuickAccessSheet(locale: diary.locale),
    );

/// Android's own screens for writing and choosing a file.
class Files {
  static const _host = MethodChannel('uttachathu/host');

  /// False when the person went back without saving.
  static Future<bool> save(String name, Uint8List bytes) async =>
      await _host.invokeMethod<bool>('saveFile', {
        'name': name,
        'bytes': bytes,
      }) ??
      false;

  static Future<Uint8List?> open() => _host.invokeMethod<Uint8List>('openFile');
}

/// The profile, the family, settings, and what happens to the diary's data.
class YouPage extends StatefulWidget {
  const YouPage({
    super.key,
    required this.diary,
    required this.onLanguage,
    required this.onTour,
  });
  final Diary diary;
  final Future<void> Function(String locale) onLanguage;
  final VoidCallback onTour;

  @override
  State<YouPage> createState() => _YouPageState();
}

class _YouPageState extends State<YouPage> {
  List<Reminder> reminders = [];
  bool working = false;

  Diary get diary => widget.diary;
  String tr(String key) => diary.tr(key);

  @override
  void initState() {
    super.initState();
    unawaited(readReminders());
  }

  Future<void> readReminders() async {
    try {
      final found = await Reminders.all();
      if (mounted) setState(() => reminders = found);
    } catch (_) {
      // Shown only when there are some.
    }
  }

  void say(String key) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(tr(key))));

  Future<void> work(Future<void> Function() what, String failed) async {
    if (working) return;
    setState(() => working = true);
    try {
      await what();
    } catch (error) {
      debugPrint('Diary file: ${error.runtimeType}');
      if (mounted) say(failed);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<bool> sure(String title, String words, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(tr(title)),
          content: Text(tr(words)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr(action)),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> save() => work(() async {
    if (!await sure('saveCopy', 'saveCopyText', 'save')) return;
    final done = await Files.save(
      'uttachathu-${dayOf(DateTime.now())}.json',
      await diary.store.copy(),
    );
    if (done && mounted) say('copySaved');
  }, 'copyFailed');

  Future<void> restore() => work(() async {
    if (!await sure('restoreCopy', 'restoreCopyText', 'chooseFile')) return;
    final bytes = await Files.open();
    if (bytes == null) return;
    await diary.store.restore(bytes);
    if (mounted) say('copyRestored');
  }, 'restoreFailed');

  Future<void> deleteAll() => work(() async {
    if (!await askToDelete(
      context,
      diary,
      tr('deleteAll'),
      tr('deleteAllText'),
    )) {
      return;
    }
    await diary.store.deleteEverything();
    if (mounted) say('allDeleted');
  }, 'diaryFailed');

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([diary, MapChoice.on]),
    builder: (context, _) => DiaryPage(
      diary: diary,
      title: tr('you'),
      detail: tr('onThisPhone'),
      children: [
        Watch<Body?>(
          diary: diary,
          load: (store) => store.body(),
          builder: (context, body) => Panel(
            title: tr('profile'),
            children: [
              DiaryLine(
                icon: Icons.person_outline,
                title: tr(body == null ? 'setProfile' : 'aboutYou'),
                detail: body == null
                    ? tr('wantDeficitText')
                    : '${body.ageIn(DateTime.now().year)} ${tr('years')} · '
                          '${body.cm} cm · ${body.kg.round()} kg',
                onTap: () => unawaited(openBody(context, diary)),
              ),
              const Divider(height: 1),
              DiaryLine(
                icon: Icons.group_outlined,
                title: tr('tourFamily'),
                onTap: () => unawaited(showFamily(context, diary)),
              ),
            ],
          ),
        ),
        Panel(
          title: tr('settings'),
          children: [
            DiaryLine(
              icon: Icons.translate,
              title: tr('language'),
              detail: languages[diary.locale],
              onTap: () async {
                final next = await pickLanguage(context, diary.locale);
                if (next != null) await widget.onLanguage(next);
              },
            ),
            const Divider(height: 1),
            DiaryLine(
              icon: Icons.bolt,
              title: tr('quickTitle'),
              onTap: () => unawaited(showQuick(context, diary)),
            ),
            const Divider(height: 1),
            DiaryLine(
              icon: Icons.map_outlined,
              title: tr('mapSetting'),
              detail: tr(MapChoice.on.value == true ? 'mapIsOn' : 'mapIsOff'),
              onTap: () => unawaited(MapChoice.ask(context, diary)),
            ),
            if (reminders.isNotEmpty) ...[
              const Divider(height: 1),
              DiaryLine(
                icon: Icons.notifications_none,
                title: tr('remindList'),
                onTap: () async {
                  await showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) =>
                        ReminderList(locale: diary.locale, saved: reminders),
                  );
                  await readReminders();
                },
              ),
            ],
            const Divider(height: 1),
            DiaryLine(
              icon: Icons.slideshow,
              title: tr('helpTour'),
              onTap: widget.onTour,
            ),
          ],
        ),
        Panel(
          title: tr('yourData'),
          children: [
            Text(
              tr('yourDataText'),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 6),
            DiaryLine(icon: Icons.save_alt, title: tr('saveCopy'), onTap: save),
            const Divider(height: 1),
            DiaryLine(
              icon: Icons.settings_backup_restore,
              title: tr('restoreCopy'),
              onTap: restore,
            ),
            const Divider(height: 1),
            DiaryLine(
              icon: Icons.delete_outline,
              title: tr('deleteAll'),
              onTap: deleteAll,
            ),
          ],
        ),
      ],
    ),
  );
}
