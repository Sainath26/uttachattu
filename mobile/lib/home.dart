import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'activity.dart';
import 'api.dart';
import 'copy.dart';
import 'diary_look.dart';
import 'energy.dart';
import 'food.dart';
import 'haptics.dart';
import 'language.dart';
import 'look.dart';
import 'month.dart';
import 'packs.dart';
import 'record.dart';
import 'route_map.dart';
import 'store.dart';
import 'today.dart';
import 'tour.dart';
import 'you.dart';

/// The main screens with the bar under them: today, packs, activity and month.
class Home extends StatefulWidget {
  const Home({super.key, required this.store, required this.scanner, this.api});
  final Store store;

  /// Builds the camera screen, which is also used without this home.
  final Widget Function() scanner;

  /// Only to wake the server early. Null makes one for that.
  final ScanApi? api;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  late final diary = Diary(widget.store)
    ..scan = scan
    ..api = widget.api;
  int tab = 0;
  String today = dayOf(DateTime.now());
  bool ready = false;

  String tr(String key) => diary.tr(key);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(begin());
  }

  Future<void> readLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    final phone = WidgetsBinding.instance.platformDispatcher.locale;
    final chosen = prefs.getString('language') ?? '${phone.languageCode}-IN';
    if (mounted) {
      diary.locale = languages.containsKey(chosen) ? chosen : 'en-IN';
    }
  }

  Future<void> begin() async {
    await readLanguage();
    await MapChoice.load();
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => ready = true);
    unawaited(wake());
    // Someone who knows the scanner sees only what is new.
    if (prefs.getBool('overview') != true) {
      await showTour(onlyOverview: prefs.getBool('toured') ?? false);
    }
    if (mounted) await offerUnfinished(context, diary);
  }

  /// The free server sleeps when nobody uses it. Waking it now makes the first
  /// scan quicker. What it answers does not matter here.
  Future<void> wake() async {
    final api = widget.api ?? ScanApi();
    try {
      await api.capabilities();
    } catch (_) {
      // The scanner says so when it cannot be reached.
    } finally {
      if (widget.api == null) api.dispose();
    }
  }

  Future<void> showTour({bool onlyOverview = false}) async {
    final choice = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => Tour(
          locale: diary.locale,
          onLanguage: (next) => unawaited(setLanguage(next)),
          onFamily: () => unawaited(showFamily(context, diary)),
          onQuick: () => unawaited(showQuick(context, diary)),
          overview: true,
          onlyOverview: onlyOverview,
        ),
      ),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('toured', true);
    await prefs.setBool('overview', true);
    if (choice == 'profile' && mounted) await openBody(context, diary);
  }

  Future<void> setLanguage(String next) async {
    diary.locale = next;
    await (await SharedPreferences.getInstance()).setString('language', next);
  }

  Future<void> chooseLanguage() async {
    final next = await pickLanguage(context, diary.locale);
    if (next != null && mounted) await setLanguage(next);
  }

  Future<void> scan() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => widget.scanner(),
      ),
    );
    await readLanguage(); // it can be changed there too
  }

  Future<void> openYou() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => YouPage(
        diary: diary,
        onLanguage: setLanguage,
        onTour: () => unawaited(showTour()),
      ),
    ),
  );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // The small panel may have saved a scan, and the day may have changed.
    setState(() => today = dayOf(DateTime.now()));
    diary.store.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    diary.dispose();
    super.dispose();
  }

  Future<void> add() async {
    Haptics.pressed();
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddSheet(diary),
    );
    if (!mounted) return;
    switch (choice) {
      case 'scan':
        await scan();
      case 'food':
        await openFood(context, diary);
      case 'record':
        await openRecorder(context, diary);
      case 'hand':
        await openByHand(context, diary);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const Scaffold(backgroundColor: paper);
    return ListenableBuilder(
      listenable: diary,
      builder: (context, _) {
        // The name helps someone who cannot read the language in use. Narrow
        // screens and large text have room for the letter only.
        final roomy =
            MediaQuery.sizeOf(context).width >= 380 &&
            MediaQuery.textScalerOf(context).scale(1) <= 1.2;
        final you = [
          LanguageButton(
            locale: diary.locale,
            small: !roomy,
            onPressed: () => unawaited(chooseLanguage()),
          ),
          const SizedBox(width: 4),
          IconButton.filled(
            onPressed: openYou,
            tooltip: tr('you'),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: leaf,
            ),
            icon: const Icon(Icons.person_outline),
          ),
        ];
        return PopScope(
          canPop: tab == 0,
          onPopInvokedWithResult: (popped, _) {
            if (!popped) setState(() => tab = 0);
          },
          child: Scaffold(
            body: Column(
              children: [
                Expanded(
                  // The bar below already keeps clear of Android's buttons.
                  child: MediaQuery.removePadding(
                    context: context,
                    removeBottom: true,
                    child: IndexedStack(
                      index: tab,
                      children: [
                        DiaryPage(
                          diary: diary,
                          back: false,
                          title: tr('today'),
                          detail: diary.longDay(today),
                          actions: you,
                          children: [DayCards(diary: diary, day: today)],
                        ),
                        PacksPage(diary: diary, actions: you),
                        ActivitiesPage(diary: diary, actions: you),
                        MonthPage(diary: diary, actions: you),
                      ],
                    ),
                  ),
                ),
                ValueListenableBuilder(
                  valueListenable: Recorder.running,
                  builder: (context, running, _) => running
                      ? _Running(
                          diary: diary,
                          onTap: () => unawaited(openRecorder(context, diary)),
                        )
                      : const SizedBox.shrink(),
                ),
                _Bar(
                  diary: diary,
                  tab: tab,
                  onTab: (next) {
                    Haptics.choice();
                    setState(() => tab = next);
                  },
                  onAdd: add,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Leads back to a recording whose screen was closed.
class _Running extends StatelessWidget {
  const _Running({required this.diary, required this.onTap});
  final Diary diary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: night,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 14, 18),
        child: Row(
          children: [
            const Icon(Icons.fiber_manual_record, color: mango, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                diary.tr('recording'),
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(color: Colors.white),
              ),
            ),
            const Icon(Icons.keyboard_arrow_up, color: Colors.white),
          ],
        ),
      ),
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.diary,
    required this.tab,
    required this.onTab,
    required this.onAdd,
  });
  final Diary diary;
  final int tab;
  final void Function(int tab) onTab;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    Widget item(int index, IconData icon, String key) => Expanded(
      child: Semantics(
        selected: tab == index,
        button: true,
        child: InkWell(
          onTap: () => onTab(index),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 7, 2, 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 3,
                  ),
                  decoration: ShapeDecoration(
                    color: tab == index ? pale : null,
                    shape: const StadiumBorder(),
                  ),
                  child: Icon(icon, color: tab == index ? leaf : soft),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    diary.tr(key),
                    maxLines: 1,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontSize: 13,
                      color: tab == index ? leaf : soft,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: line)),
        ),
        child: SafeArea(
          top: false,
          child: DiaryPage.middle(
            Row(
              children: [
                item(0, Icons.home_outlined, 'today'),
                item(1, Icons.inventory_2_outlined, 'packs'),
                Transform.translate(
                  offset: const Offset(0, -12),
                  child: Tooltip(
                    message: diary.tr('record'),
                    child: Semantics(
                      button: true,
                      label: diary.tr('record'),
                      excludeSemantics: true,
                      onTap: onAdd,
                      child: Material(
                        color: mango,
                        shape: const CircleBorder(
                          side: BorderSide(color: leaf, width: 3),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: onAdd,
                          child: const SizedBox.square(
                            dimension: 64,
                            child: Icon(Icons.add, size: 32, color: ink),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                item(2, Icons.directions_run, 'activity'),
                item(3, Icons.calendar_month_outlined, 'month'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddSheet extends StatelessWidget {
  const _AddSheet(this.diary);
  final Diary diary;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(diary.tr('recordWhat'), style: text.titleLarge),
            ),
            const SizedBox(height: 12),
            for (final (key, icon, title, detail) in [
              ('scan', Icons.photo_camera_outlined, 'scanPack', 'scanPackText'),
              ('food', Icons.restaurant, 'addFood', 'addFoodText'),
              (
                'record',
                Icons.directions_run,
                'startActivity',
                'startActivityText',
              ),
              ('hand', Icons.edit_outlined, 'byHand', 'byHandText'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.pop(context, key),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 24,
                            backgroundColor: key == 'scan' ? mango : pale,
                            child: Icon(
                              icon,
                              color: key == 'scan' ? ink : leaf,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(diary.tr(title), style: text.titleMedium),
                                Text(diary.tr(detail), style: text.bodySmall),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
