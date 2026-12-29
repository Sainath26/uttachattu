import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'haptics.dart';
import 'language.dart';
import 'look.dart';
import 'reminders.dart';

/// Screens for someone who has never seen the app. Shown on the first start, and
/// again from the help page. Everything on them is made up.
class Tour extends StatefulWidget {
  const Tour({
    super.key,
    required this.locale,
    required this.onLanguage,
    required this.onFamily,
    required this.onQuick,
    this.overview = false,
    this.onlyOverview = false,
    this.start = 0,
  });
  final String locale;
  final void Function(String locale) onLanguage;
  final VoidCallback onFamily;
  final VoidCallback onQuick;

  /// Ends with what the diary does, and gives 'profile' back when the person
  /// wants to set theirs up.
  final bool overview;

  /// For someone who saw the other pages before the diary existed.
  final bool onlyOverview;

  /// The page to open on.
  final int start;

  @override
  State<Tour> createState() => _TourState();
}

class _TourState extends State<Tour> {
  int get pages => widget.onlyOverview
      ? 1
      : widget.overview
      ? 7
      : 5;
  bool get atOverview => widget.overview && at == pages - 1;
  late final screens = PageController(initialPage: widget.start);
  late String locale = widget.locale;
  late int at = widget.start;

  String tr(String key) => wording(locale, key);

  @override
  void dispose() {
    screens.dispose();
    super.dispose();
  }

  void next() {
    if (at == pages - 1) return Navigator.pop(context);
    if (MediaQuery.disableAnimationsOf(context)) {
      screens.jumpToPage(at + 1);
    } else {
      screens.nextPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: at == 0,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) screens.jumpToPage(at - 1);
    },
    child: Scaffold(
      body: Column(
        children: [
          Expanded(
            child: PageView(
              controller: screens,
              onPageChanged: (page) {
                Haptics.choice();
                setState(() => at = page);
              },
              children: widget.onlyOverview
                  ? [
                      page(
                        _Overview(tr: tr),
                        tr('overview'),
                        tr('overviewText'),
                        extra: Text(
                          tr('tourKeptText'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ),
                    ]
                  : widget.overview
                  ? wholeApp()
                  : scanning(),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    label: '${at + 1} / $pages',
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var dot = 0; dot < pages; dot++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: dot == at ? 26 : 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: dot == at ? leaf : line,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (atOverview) ...[
                    FilledButton(
                      onPressed: () => Navigator.pop(context, 'profile'),
                      child: Text(tr('setProfile')),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(tr('justScan')),
                    ),
                  ] else
                    FilledButton(
                      onPressed: next,
                      child: Text(
                        tr(at == pages - 1 ? 'tourStart' : 'tourNext'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// Everything the app does: one page for all of it, then one for each part.
  List<Widget> wholeApp() => [
    page(
      _Overview(tr: tr),
      tr('tourAll'),
      tr('tourAllText'),
      extra: languageChoice(),
    ),
    page(_Example(tr: tr), tr('tourWelcome'), tr('tourPackText')),
    page(_GoodPhoto(tr: tr), tr('tourWhat'), tr('tourPhotoText')),
    page(_Plate(tr: tr), tr('tourFood'), tr('tourFoodText')),
    page(_Route(tr: tr), tr('tourMove'), tr('tourMoveText')),
    page(_Days(tr: tr), tr('tourDay'), tr('tourDayText')),
    page(
      const _Kept(),
      tr('tourKept'),
      tr('tourKeptText'),
      extra: OutlinedButton.icon(
        onPressed: widget.onFamily,
        icon: const Icon(Icons.group_outlined),
        label: Text(tr('tourFamily')),
      ),
    ),
  ];

  /// Only how to scan, as opened from the scanner.
  List<Widget> scanning() => [
    page(
      const _Scanned(),
      tr('tourWelcome'),
      tr('tourWelcomeText'),
      extra: languageChoice(),
    ),
    page(_Pack(tr: tr), tr('tourWhat'), tr('tourWhatText')),
    page(_GoodPhoto(tr: tr), tr('tourPhoto'), tr('tourPhotoText')),
    page(_Example(tr: tr), tr('tourGet'), tr('tourGetText')),
    page(
      const _Family(),
      tr('tourYours'),
      tr('tourYoursText'),
      extra: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            onPressed: widget.onFamily,
            icon: const Icon(Icons.group_outlined),
            label: Text(tr('tourFamily')),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: widget.onQuick,
            icon: const Icon(Icons.bolt),
            label: Text(tr('quickTitle')),
          ),
        ],
      ),
    ),
  ];

  void setLanguage(String next) {
    setState(() => locale = next);
    widget.onLanguage(next);
  }

  Future<void> chooseLanguage() async {
    final next = await pickLanguage(context, locale);
    if (next != null && mounted) setLanguage(next);
  }

  Widget languageChoice() => Wrap(
    alignment: WrapAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final entry in languages.entries)
        ChoiceChip(
          label: Text(entry.value),
          selected: entry.key == locale,
          onSelected: (_) {
            Haptics.choice();
            setLanguage(entry.key);
          },
        ),
    ],
  );

  /// A picture on yellow over its words. All of it scrolls when large text
  /// leaves too little room.
  Widget page(Widget picture, String title, String words, {Widget? extra}) {
    final text = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: Column(
          children: [
            ColoredBox(
              color: mango,
              child: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 10, 0),
                      child: Row(
                        children: [
                          LanguageButton(
                            locale: locale,
                            onPressed: () => unawaited(chooseLanguage()),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: TextButton(
                                onPressed: () => Navigator.pop(context),
                                style: TextButton.styleFrom(
                                  foregroundColor: ink,
                                ),
                                child: Text(tr('tourSkip')),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: (box.maxHeight * .46).clamp(250, 400),
                      width: double.infinity,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
                        // Pictures keep their shape at any text size.
                        child: ExcludeSemantics(
                          child: MediaQuery.withNoTextScaling(
                            child: FittedBox(child: picture),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const PacketEdge(),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 18, 28, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: text.headlineSmall,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    words,
                    textAlign: TextAlign.center,
                    style: text.bodyLarge?.copyWith(color: soft),
                  ),
                  if (extra != null) ...[const SizedBox(height: 18), extra],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _print = TextStyle(
  fontFamily: 'Anek Latin',
  color: ink,
  fontSize: 11,
  height: 1.35,
  letterSpacing: 0,
);

/// Made-up print, as on the back of a pack.
class _Label extends StatelessWidget {
  const _Label({this.mark = false});

  /// Boxes round the parts that matter.
  final bool mark;

  Widget part(Widget child) => Container(
    margin: const EdgeInsets.only(bottom: 7),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
    decoration: BoxDecoration(
      color: mark ? amber : null,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: mark ? leaf : Colors.transparent, width: 2),
    ),
    child: child,
  );

  @override
  Widget build(BuildContext context) => Container(
    width: 220,
    padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      boxShadow: const [
        BoxShadow(
          color: Color(0x33000000),
          blurRadius: 18,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: DefaultTextStyle(
      style: _print,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          part(
            const Text(
              'INGREDIENTS: Wheat flour, sugar, palm oil, milk solids, salt, emulsifier (INS 322).\nCONTAINS WHEAT, MILK.',
            ),
          ),
          part(
            Column(
              children: [
                for (final (name, amount) in [
                  ('NUTRITION', 'per 100 g'),
                  ('Energy', '482 kcal'),
                  ('Total sugars', '24.6 g'),
                  ('Added sugars', '22.1 g'),
                  ('Sodium', '312 mg'),
                ])
                  Container(
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: line)),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: name == 'NUTRITION'
                                ? const TextStyle(fontWeight: FontWeight.w700)
                                : null,
                          ),
                        ),
                        Text(
                          amount,
                          style: name == 'NUTRITION'
                              ? const TextStyle(fontWeight: FontWeight.w700)
                              : null,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          part(const Text('NET QUANTITY: 200 g')),
        ],
      ),
    ),
  );
}

/// A label with the reading line across it.
class _Scanned extends StatelessWidget {
  const _Scanned();

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(40, 8, 40, 30),
        child: Transform.rotate(angle: -.05, child: const _Label()),
      ),
      Positioned(
        left: 0,
        right: 0,
        child: Container(
          height: 5,
          decoration: BoxDecoration(
            color: leaf,
            borderRadius: BorderRadius.circular(3),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66123c2f),
                blurRadius: 18,
                spreadRadius: 4,
              ),
            ],
          ),
        ),
      ),
      // The word for sugar in the four Indian languages.
      const Positioned(
        bottom: 0,
        child: _Tag('சர்க்கரை · చక్కెర · चीनी · ಸಕ್ಕರೆ'),
      ),
    ],
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.words, {this.icon});
  final String words;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: leaf,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: mango),
          const SizedBox(width: 6),
        ],
        Text(
          words,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

/// The parts of a pack to include in the photo.
class _Pack extends StatelessWidget {
  const _Pack({required this.tr});
  final String Function(String key) tr;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const _Label(mark: true),
      const SizedBox(width: 12),
      SizedBox(
        height: 250,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Tag(tr('ingredients'), icon: Icons.check),
            _Tag(tr('nutrition'), icon: Icons.check),
            _Tag(tr('tagWeight'), icon: Icons.check),
          ],
        ),
      ),
    ],
  );
}

/// One good photo and three that are hard to read.
class _GoodPhoto extends StatelessWidget {
  const _GoodPhoto({required this.tr});
  final String Function(String key) tr;

  Widget shot(BuildContext context, String key, bool good, Widget label) =>
      SizedBox(
        width: 146,
        child: Column(
          children: [
            Container(
              height: 104,
              width: 146,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xff4a4038),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: good ? leaf : Colors.white, width: 4),
              ),
              child: label,
            ),
            const SizedBox(height: 5),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  good ? Icons.check_circle : Icons.cancel,
                  size: 18,
                  color: ink,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tr(key),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    const near = FittedBox(fit: BoxFit.cover, child: _Label());
    return SizedBox(
      width: 306,
      child: Wrap(
        spacing: 14,
        runSpacing: 10,
        children: [
          shot(context, 'photoGood', true, near),
          shot(
            context,
            'photoFar',
            false,
            const Center(
              child: SizedBox(height: 44, child: FittedBox(child: _Label())),
            ),
          ),
          shot(
            context,
            'photoBlurred',
            false,
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 3.2, sigmaY: 3.2),
              child: near,
            ),
          ),
          shot(
            context,
            'photoDark',
            false,
            const Stack(
              fit: StackFit.expand,
              children: [
                near,
                ColoredBox(color: Color(0xd9000000)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A made-up result.
class _Example extends StatelessWidget {
  const _Example({required this.tr});
  final String Function(String key) tr;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget strip(IconData icon, String words, {bool strong = false}) =>
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: strong ? amber : pale,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: strong ? amberInk : leaf),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  words,
                  style: text.bodyMedium?.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
    return Container(
      width: 310,
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '49.2 g',
            style: text.displayLarge?.copyWith(
              fontSize: 50,
              fontWeight: FontWeight.w600,
              letterSpacing: -2,
              height: 1.15,
              color: ink,
            ),
          ),
          Text(
            '${tr('totalSugars')} · ${tr('thisPack')}',
            style: text.bodyMedium?.copyWith(color: soft),
          ),
          strip(
            Icons.campaign_outlined,
            '${tr('t_allergen')}: ${tr('a_milk')}, ${tr('a_gluten')}',
            strong: true,
          ),
          strip(Icons.mic_none, tr('s_dates')),
          strip(Icons.volume_up_outlined, tr('readAll')),
        ],
      ),
    );
  }
}

class _Family extends StatelessWidget {
  const _Family();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 280,
    height: 220,
    child: Stack(
      alignment: Alignment.center,
      children: [
        for (final (x, size, icon) in [
          (-.95, 96.0, Icons.face_3),
          (.95, 96.0, Icons.face_6),
          (0.0, 132.0, Icons.face),
        ])
          Align(
            alignment: Alignment(x, .1),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: x == 0 ? leaf : Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: mango, width: 5),
              ),
              child: Icon(icon, size: size * .55, color: x == 0 ? mango : leaf),
            ),
          ),
      ],
    ),
  );
}

/// The four things the app does, one step further in each time.
class _Overview extends StatelessWidget {
  const _Overview({required this.tr});
  final String Function(String key) tr;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 340,
    child: Column(
      children: [
        for (final (index, (icon, key)) in const [
          (Icons.document_scanner_outlined, 'doScan'),
          (Icons.restaurant, 'doEat'),
          (Icons.directions_run, 'doMove'),
          (Icons.calendar_month_outlined, 'doMonth'),
        ].indexed)
          Padding(
            padding: EdgeInsets.only(
              top: 10,
              left: index * 18,
              right: (3 - index) * 18,
            ),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: pale,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: leaf),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      tr(key),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// How the app works, for whenever someone wants it again.
class HelpPage extends StatelessWidget {
  const HelpPage({
    super.key,
    required this.locale,
    required this.onTour,
    required this.onFamily,
    required this.onQuick,
    this.reminders,
    this.onReminders,
    this.onAgreed,
  });
  final String locale;
  final VoidCallback onTour;
  final VoidCallback onFamily;
  final VoidCallback onQuick;

  /// The row to list these is shown only when there are some.
  final Future<List<Reminder>>? reminders;
  final VoidCallback? onReminders;

  /// Null until the notices have been agreed to.
  final VoidCallback? onAgreed;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: reminders,
    builder: (context, found) => page(context, found.data?.isNotEmpty ?? false),
  );

  Widget page(BuildContext context, bool reminded) {
    String tr(String key) => wording(locale, key);
    final text = Theme.of(context).textTheme;
    Widget row(IconData icon, String title, VoidCallback onTap) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      leading: Icon(icon, color: leaf),
      title: Text(title, style: text.titleMedium),
      trailing: const Icon(Icons.chevron_right, color: soft),
      onTap: onTap,
    );
    final rows = [
      row(Icons.bolt, tr('quickTitle'), onQuick),
      row(Icons.group_outlined, tr('tourFamily'), onFamily),
      if (onReminders case final open? when reminded)
        row(Icons.notifications_none, tr('remindList'), open),
      if (onAgreed case final open?)
        row(Icons.privacy_tip_outlined, tr('agreed'), open),
    ];
    return Scaffold(
      body: Column(
        children: [
          ColoredBox(
            color: mango,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(tr('help'), style: text.titleLarge),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      tooltip: tr('close'),
                      color: ink,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const PacketEdge(),
          Expanded(
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      onPressed: onTour,
                      icon: const Icon(Icons.slideshow),
                      label: Text(tr('helpTour')),
                    ),
                    const SizedBox(height: 14),
                    Panel(
                      icon: Icons.photo_camera_outlined,
                      title: tr('howTitle'),
                      children: [
                        for (final (icon, step) in [
                          (Icons.flip_camera_android_outlined, 'howSide'),
                          (Icons.zoom_in, 'howClose'),
                          (Icons.light_mode_outlined, 'howLight'),
                          (Icons.photo_library_outlined, 'howParts'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(icon, size: 24, color: leaf),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(tr(step), style: text.bodyLarge),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (final (index, row) in rows.indexed) ...[
                            if (index > 0) const Divider(height: 1),
                            row,
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A white card for a made-up example.
class _Card extends StatelessWidget {
  const _Card({required this.children, this.dark = false});
  final List<Widget> children;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
    width: 310,
    padding: const EdgeInsets.all(18),
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: dark ? night : Colors.white,
      borderRadius: BorderRadius.circular(24),
      boxShadow: const [
        BoxShadow(
          color: Color(0x33000000),
          blurRadius: 18,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

Widget _big(BuildContext context, String number, String unit, {Color? color}) =>
    Text.rich(
      TextSpan(
        text: number,
        children: [
          TextSpan(
            text: ' $unit',
            style: const TextStyle(fontSize: 20, letterSpacing: 0),
          ),
        ],
      ),
      style: Theme.of(context).textTheme.displayLarge?.copyWith(
        fontSize: 50,
        fontWeight: FontWeight.w600,
        letterSpacing: -2,
        height: 1.15,
        color: color ?? ink,
      ),
    );

/// A dish with its amount and calories.
class _Plate extends StatelessWidget {
  const _Plate({required this.tr});
  final String Function(String key) tr;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _Card(
      children: [
        Text(tr('exampleDish'), style: text.titleLarge?.copyWith(color: ink)),
        Text(
          '2 × ${tr('u_piece')}',
          style: text.bodyMedium?.copyWith(color: soft),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 44,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var at = 0; at < 13; at++)
                Container(
                  width: at == 6 ? 7 : 2.5,
                  height: at == 6
                      ? 44
                      : at % 3 == 0
                      ? 28
                      : 16,
                  decoration: BoxDecoration(
                    color: at == 6 ? mango : line,
                    borderRadius: BorderRadius.circular(4),
                    border: at == 6 ? Border.all(color: ink) : null,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        _big(context, '306', 'kcal'),
        const SizedBox(height: 6),
        Row(
          children: [
            const Icon(Icons.auto_awesome, size: 18, color: leaf),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Sarvam AI · ${tr('estimated')}',
                style: text.bodyMedium?.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A run being recorded.
class _Route extends StatelessWidget {
  const _Route({required this.tr});
  final String Function(String key) tr;

  @override
  Widget build(BuildContext context) => _Card(
    dark: true,
    children: [
      const SizedBox(
        height: 150,
        child: CustomPaint(painter: _RouteLine(), size: Size.infinite),
      ),
      const SizedBox(height: 10),
      _big(context, '3.20', 'km', color: Colors.white),
      Text(
        '21:40 · ${tr('k_run')}',
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: const Color(0xffc3cec7)),
      ),
    ],
  );
}

class _RouteLine extends CustomPainter {
  const _RouteLine();

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(double x, double y) => Offset(x * size.width, y * size.height);
    final start = at(.06, .9), end = at(.94, .2);
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(
        size.width * .3,
        size.height * .95,
        size.width * .12,
        size.height * .25,
        size.width * .4,
        size.height * .2,
      )
      ..cubicTo(
        size.width * .68,
        size.height * .15,
        size.width * .5,
        size.height * .85,
        size.width * .74,
        size.height * .8,
      )
      ..quadraticBezierTo(size.width * .92, size.height * .75, end.dx, end.dy);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..color = mango,
    );
    for (final (spot, color) in [(start, Colors.white), (end, mango)]) {
      canvas
        ..drawCircle(spot, 9, Paint()..color = Colors.white)
        ..drawCircle(spot, 6, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_RouteLine old) => false;
}

/// A day's deficit over some days of its month.
class _Days extends StatelessWidget {
  const _Days({required this.tr});
  final String Function(String key) tr;

  @override
  Widget build(BuildContext context) => _Card(
    children: [
      Text(
        tr('deficit'),
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(color: soft, height: 1.2),
      ),
      _big(context, '420', 'kcal'),
      const SizedBox(height: 10),
      for (final week in const ['ddsdns', 'sddsdd', 'dnddsd'])
        Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Row(
            children: [
              for (final (at, day) in week.split('').indexed) ...[
                if (at > 0) const SizedBox(width: 7),
                Expanded(
                  child: Container(
                    height: 34,
                    decoration: BoxDecoration(
                      color: switch (day) {
                        'd' => leaf,
                        's' => mango,
                        _ => Colors.white,
                      },
                      border: day == 'n' ? Border.all(color: line) : null,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
    ],
  );
}

/// The diary locked inside a phone.
class _Kept extends StatelessWidget {
  const _Kept();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 230,
    height: 300,
    child: Stack(
      alignment: Alignment.topCenter,
      children: [
        Container(
          width: 170,
          height: 270,
          padding: const EdgeInsets.fromLTRB(14, 30, 14, 14),
          decoration: BoxDecoration(
            color: paper,
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: ink, width: 7),
          ),
          child: Column(
            children: [
              for (final icon in [
                Icons.inventory_2_outlined,
                Icons.restaurant,
                Icons.directions_run,
              ])
                Container(
                  margin: const EdgeInsets.only(bottom: 9),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(icon, color: leaf),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          height: 8,
                          decoration: BoxDecoration(
                            color: line,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const Positioned(
          bottom: 0,
          child: CircleAvatar(
            radius: 38,
            backgroundColor: mango,
            child: CircleAvatar(
              radius: 33,
              backgroundColor: leaf,
              child: Icon(Icons.lock, size: 34, color: mango),
            ),
          ),
        ),
      ],
    ),
  );
}
