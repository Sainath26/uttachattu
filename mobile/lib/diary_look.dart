import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'copy.dart';
import 'energy.dart';
import 'look.dart';
import 'store.dart';
import 'words_diary.dart';

/// What every screen of the diary needs: the database and the language.
class Diary extends ChangeNotifier {
  Diary(this.store) {
    store.addListener(notifyListeners);
  }
  final Store store;
  String _locale = 'en-IN';
  String get locale => _locale;
  set locale(String next) {
    if (next == _locale) return;
    _locale = next;
    notifyListeners();
  }

  /// Opens the scanner. Set by the home screen, which knows how to build it.
  Future<void> Function() scan = () async {};

  /// Only for looking up a dish. Null makes one for that.
  ScanApi? api;

  String tr(String key) => wording(_locale, key);

  /// A phrase with its blanks filled in.
  String say(String key, Map<String, Object> parts) => parts.entries.fold(
    tr(key),
    (text, part) => text.replaceAll('{${part.key}}', '${part.value}'),
  );

  String month(int month) => monthNames[_locale]![month - 1];

  /// Such as "Tuesday, 29 December".
  String longDay(String day) {
    final date = dateOf(day);
    return '${dayNames[_locale]![date.weekday - 1]}, ${date.day} ${month(date.month)}';
  }

  /// Today, yesterday, or such as "26 December".
  String shortDay(String day) {
    final now = DateTime.now();
    if (day == dayOf(now)) return tr('today');
    if (day == dayOf(DateTime(now.year, now.month, now.day - 1))) {
      return tr('yesterday');
    }
    final date = dateOf(day);
    return '${date.day} ${month(date.month)}'
        '${date.year == now.year ? '' : ' ${date.year}'}';
  }

  @override
  void dispose() {
    store.removeListener(notifyListeners);
    super.dispose();
  }
}

/// A whole number with commas the Indian way, such as 1,23,456.
String grouped(num value) {
  final digits = value.round().abs().toString();
  final last = digits.length > 3 ? digits.length - 3 : 0;
  final front = digits
      .substring(0, last)
      .replaceAllMapped(RegExp(r'(?<=\d)(?=(\d\d)+$)'), (_) => ',');
  return '${value.round() < 0 ? '−' : ''}'
      '${front.isEmpty ? '' : '$front,'}${digits.substring(last)}';
}

String kcalText(num value) => '${grouped(value)} kcal';

/// Such as 31:12 or 1:02:45.
String clock(Duration time) {
  String two(int number) => '$number'.padLeft(2, '0');
  final minutes = time.inMinutes % 60, seconds = two(time.inSeconds % 60);
  return time.inHours > 0
      ? '${time.inHours}:${two(minutes)}:$seconds'
      : '$minutes:$seconds';
}

/// Reads from the database, and again whenever something in it changes.
class Watch<T> extends StatefulWidget {
  const Watch({
    super.key,
    required this.diary,
    required this.load,
    this.of,
    required this.builder,
  });
  final Diary diary;
  final Future<T> Function(Store store) load;

  /// What it is about, such as a day. A new one is read at once.
  final Object? of;
  final Widget Function(BuildContext context, T found) builder;

  @override
  State<Watch<T>> createState() => _WatchState<T>();
}

class _WatchState<T> extends State<Watch<T>> {
  ({T value})? found;
  bool failed = false;
  int asked = 0;

  @override
  void initState() {
    super.initState();
    widget.diary.addListener(read);
    unawaited(read());
  }

  @override
  void didUpdateWidget(Watch<T> old) {
    super.didUpdateWidget(old);
    if (old.of != widget.of) unawaited(read());
  }

  Future<void> read() async {
    final turn = ++asked;
    try {
      final value = await widget.load(widget.diary.store);
      if (mounted && turn == asked) {
        setState(() {
          found = (value: value);
          failed = false;
        });
      }
    } catch (error) {
      debugPrint('Diary could not be read: $error');
      if (mounted && turn == asked) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    widget.diary.removeListener(read);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: NoticeBox(
          kind: NoticeKind.problem,
          text: widget.diary.tr('diaryFailed'),
          action: widget.diary.tr('tryAgain'),
          onAction: read,
        ),
      );
    }
    final now = found;
    return now == null
        ? const SizedBox.shrink()
        : widget.builder(context, now.value);
  }
}

/// A page under the mango header. With [bottom] its button stays in reach.
class DiaryPage extends StatelessWidget {
  const DiaryPage({
    super.key,
    required this.diary,
    required this.title,
    this.detail,
    this.back = true,
    this.actions = const [],
    this.bottom,
    this.controller,
    required this.children,
  });
  final Diary diary;
  final String title;
  final String? detail;

  /// Off on the main screens, which show the scan button instead.
  final bool back;
  final List<Widget> actions;
  final Widget? bottom;
  final ScrollController? controller;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: Column(
        children: [
          ColoredBox(
            color: mango,
            child: SafeArea(
              bottom: false,
              child: middle(
                Padding(
                  padding: EdgeInsets.fromLTRB(back ? 4 : 16, 6, 8, 6),
                  child: Row(
                    children: [
                      if (back)
                        IconButton(
                          onPressed: () => Navigator.maybePop(context),
                          tooltip: diary.tr('back'),
                          color: ink,
                          icon: const Icon(Icons.arrow_back),
                        )
                      else
                        _Logo(diary),
                      SizedBox(width: back ? 4 : 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: text.titleLarge?.copyWith(
                                  color: ink,
                                  height: 1.2,
                                ),
                              ),
                            ),
                            if (detail case final words?)
                              Text(
                                words,
                                style: text.bodySmall?.copyWith(
                                  color: ink,
                                  height: 1.25,
                                ),
                              ),
                          ],
                        ),
                      ),
                      ...actions,
                    ],
                  ),
                ),
              ),
            ),
          ),
          const PacketEdge(),
          Expanded(
            child: SafeArea(
              top: false,
              bottom: bottom == null,
              child: SingleChildScrollView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                child: middle(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ),
            ),
          ),
          if (bottom case final button?)
            DecoratedBox(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: line)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: middle(
                    SizedBox(width: double.infinity, child: button),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Keeps the page readable on a tablet.
  static Widget middle(Widget child) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: child,
    ),
  );
}

/// The logo of the main screens. It opens the scanner.
class _Logo extends StatelessWidget {
  const _Logo(this.diary);
  final Diary diary;

  @override
  Widget build(BuildContext context) => IconButton.filled(
    onPressed: diary.scan,
    tooltip: diary.tr('scanPack'),
    style: IconButton.styleFrom(
      backgroundColor: leaf,
      foregroundColor: Colors.white,
      fixedSize: const Size.square(42),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    icon: const Icon(Icons.document_scanner_outlined, size: 22),
  );
}

/// One entry of a list on a card.
class DiaryLine extends StatelessWidget {
  const DiaryLine({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.value,
    this.onTap,
  });
  final IconData icon;
  final String title;
  final String? detail;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // The amount goes under the name when the letters are very large.
    final large = MediaQuery.textScalerOf(context).scale(10) > 14;
    final amount = value == null ? null : Text(value!, style: text.titleMedium);
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: pale,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: leaf, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: text.titleMedium),
                      if (detail case final words?)
                        Text(words, style: text.bodySmall),
                      if (large) ?amount,
                    ],
                  ),
                ),
                if (!large && amount != null) ...[
                  const SizedBox(width: 10),
                  amount,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The one large number of a screen, with its unit.
class BigFigure extends StatelessWidget {
  const BigFigure(this.number, this.unit, {super.key, this.size = 58});
  final String number;
  final String unit;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text.rich(
          TextSpan(
            text: number,
            style: text.displayLarge?.copyWith(
              fontSize: size,
              fontWeight: FontWeight.w600,
              height: 1.1,
              letterSpacing: -2,
              color: ink,
            ),
            children: [
              TextSpan(
                text: ' $unit',
                style: text.titleLarge?.copyWith(color: ink, letterSpacing: 0),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two or three numbers side by side, each over its name.
class Figures extends StatelessWidget {
  const Figures(this.items, {super.key, this.color = ink, this.faint = soft});
  final List<(String number, String name)> items;
  final Color color;
  final Color faint;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (number, name) in items)
          Expanded(
            child: MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        number,
                        style: text.headlineSmall?.copyWith(color: color),
                      ),
                    ),
                    Text(
                      name,
                      textAlign: TextAlign.center,
                      style: text.bodySmall?.copyWith(color: faint),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Asks before something is deleted for good.
Future<bool> askToDelete(
  BuildContext context,
  Diary diary,
  String title,
  String words,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(words),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(diary.tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(diary.tr('delete')),
          ),
        ],
      ),
    ) ??
    false;

/// Asks for a name. Null when it is closed without one.
Future<String?> askName(BuildContext context, Diary diary, String now) async {
  final field = TextEditingController(text: now)
    ..selection = TextSelection(baseOffset: 0, extentOffset: now.length);
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(diary.tr('rename')),
      content: TextField(
        controller: field,
        autofocus: true,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (text) => Navigator.pop(context, text),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(diary.tr('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, field.text),
          child: Text(diary.tr('save')),
        ),
      ],
    ),
  );
  final clean = name?.trim() ?? '';
  return clean.isEmpty ? null : clean;
}
