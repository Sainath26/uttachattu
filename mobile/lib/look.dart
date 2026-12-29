import 'package:material_ui/material_ui.dart';

import 'haptics.dart';

/// Shared look of the app, matching the product page in `docs/index.html`.
/// Colours never rate a food: green and mango are only the brand, and pale
/// amber only draws attention to allergens and to what the label left unclear.
const paper = Color(0xfff3f8ef);
const ink = Color(0xff15211c);
const soft = Color(0xff55635c);
const line = Color(0xffcbd8ce);
const mango = Color(0xffffb81f);
const leaf = Color(0xff123c2f);
const amber = Color(0xffffe7b5);
const amberInk = Color(0xff68480a);
const pale = Color(0xffe3eddf);

/// The dark surround of the camera and of a photo waiting to be sent.
const night = Color(0xff0e1311);

final appTheme = () {
  final colors = ColorScheme.fromSeed(seedColor: leaf).copyWith(
    primary: leaf,
    onPrimary: Colors.white,
    primaryContainer: pale,
    onPrimaryContainer: leaf,
    secondaryContainer: const Color(0xffdfeadd),
    onSecondaryContainer: leaf,
    surface: paper,
    onSurface: ink,
    onSurfaceVariant: soft,
    outline: soft,
    outlineVariant: line,
  );
  const large = Size(48, 52);
  const label = TextStyle(
    fontFamily: 'Anek Latin',
    fontFamilyFallback: _scripts,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );
  const padding = EdgeInsets.symmetric(horizontal: 22, vertical: 10);
  final base = ThemeData(
    colorScheme: colors,
    fontFamily: 'Anek Latin',
    fontFamilyFallback: _scripts,
  );
  // Extra spacing between letters pulls Indian scripts apart.
  final text = base.textTheme;
  return base.copyWith(
    scaffoldBackgroundColor: paper,
    textTheme: text.copyWith(
      headlineSmall: text.headlineSmall?.copyWith(
        letterSpacing: 0,
        fontSize: 27,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: ink,
      ),
      titleLarge: text.titleLarge?.copyWith(
        letterSpacing: 0,
        fontWeight: FontWeight.w600,
        height: 1.35,
      ),
      titleMedium: text.titleMedium?.copyWith(
        letterSpacing: 0,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        height: 1.35,
      ),
      labelLarge: text.labelLarge?.copyWith(
        letterSpacing: 0,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: text.bodyLarge?.copyWith(
        letterSpacing: 0,
        fontSize: 17,
        height: 1.45,
      ),
      bodyMedium: text.bodyMedium?.copyWith(
        letterSpacing: 0,
        fontSize: 15,
        height: 1.45,
      ),
      bodySmall: text.bodySmall?.copyWith(
        letterSpacing: 0,
        fontSize: 14,
        height: 1.4,
        color: soft,
      ),
    ),
    dividerTheme: const DividerThemeData(color: line),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: leaf,
      linearTrackColor: line,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: large,
        padding: padding,
        shape: const StadiumBorder(),
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: large,
        padding: padding,
        shape: const StadiumBorder(),
        side: const BorderSide(color: leaf, width: 1.5),
        textStyle: label,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: label,
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: line),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: leaf,
      checkmarkColor: Colors.white,
      labelStyle: label.copyWith(
        fontSize: 15,
        color: WidgetStateColor.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? Colors.white : ink,
        ),
      ),
      side: const BorderSide(color: line, width: 1.2),
      shape: const StadiumBorder(),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: paper,
      showDragHandle: true,
    ),
  );
}();

/// Buttons on the dark camera screens.
final stageTheme = appTheme.copyWith(
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: mango,
      foregroundColor: ink,
      disabledBackgroundColor: const Color(0xff4b5650),
      disabledForegroundColor: Colors.white70,
    ).merge(appTheme.filledButtonTheme.style),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      side: const BorderSide(color: Colors.white70, width: 1.5),
    ).merge(appTheme.outlinedButtonTheme.style),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: Colors.white,
    ).merge(appTheme.textButtonTheme.style),
  ),
  progressIndicatorTheme: const ProgressIndicatorThemeData(
    color: mango,
    linearTrackColor: Color(0xff36413b),
  ),
);

const _scripts = [
  'Anek Tamil',
  'Anek Telugu',
  'Anek Devanagari',
  'Anek Kannada',
];

/// The crimped seal of a packet, along the edge of the mango header.
class PacketEdge extends StatelessWidget {
  const PacketEdge({super.key});

  @override
  Widget build(BuildContext context) => const CustomPaint(
    painter: _Crimp(),
    child: SizedBox(height: 14, width: double.infinity),
  );
}

class _Crimp extends CustomPainter {
  const _Crimp();

  @override
  void paint(Canvas canvas, Size size) {
    const dark = Color(0xffd99200), light = Color(0xffffcb57);
    canvas
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = mango);
    for (var x = 0.0; x < size.width; x += 9) {
      canvas
        ..drawRect(Rect.fromLTWH(x, 0, 2, size.height), Paint()..color = dark)
        ..drawRect(
          Rect.fromLTWH(x + 2, 0, 3, size.height),
          Paint()..color = light,
        );
    }
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - 1, size.width, 1),
      Paint()..color = dark,
    );
  }

  @override
  bool shouldRepaint(_Crimp old) => false;
}

/// One part of the page, on a white card. With [highlight] it is a pale amber
/// card instead, as for allergens.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    this.icon,
    this.title,
    this.trailing,
    this.highlight = false,
    required this.children,
  });
  final IconData? icon;
  final String? title;

  /// Sits at the end of the title line, such as the button to read it aloud.
  final Widget? trailing;
  final bool highlight;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
    decoration: BoxDecoration(
      color: highlight ? amber : Colors.white,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final heading?) ...[
          PanelTitle(
            icon: icon,
            title: heading,
            trailing: trailing,
            color: highlight ? amberInk : soft,
          ),
          const SizedBox(height: 4),
        ],
        ...children,
      ],
    ),
  );
}

class PanelTitle extends StatelessWidget {
  const PanelTitle({
    super.key,
    this.icon,
    required this.title,
    this.trailing,
    this.color = soft,
  });
  final IconData? icon;
  final String title;
  final Widget? trailing;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (icon != null) ...[
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
      ],
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: color),
          ),
        ),
      ),
      if (trailing case final end?) ...[const SizedBox(width: 8), end],
    ],
  );
}

enum NoticeKind { info, unclear, problem }

/// A short message with an icon, so that it does not rely on colour alone.
class NoticeBox extends StatelessWidget {
  const NoticeBox({
    super.key,
    required this.text,
    this.kind = NoticeKind.info,
    this.icon,
    this.action,
    this.onAction,
  });
  final String text;
  final NoticeKind kind;
  final IconData? icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (back, front, symbol) = switch (kind) {
      NoticeKind.info => (pale, ink, Icons.info_outline),
      NoticeKind.unclear => (
        amber,
        const Color(0xff4d3500),
        Icons.help_outline,
      ),
      NoticeKind.problem => (
        colors.errorContainer,
        colors.onErrorContainer,
        Icons.error_outline,
      ),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: back,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon ?? symbol, color: front, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(text, style: TextStyle(color: front, height: 1.4)),
              ),
            ],
          ),
          if (action case final label?) ...[
            const SizedBox(height: 10),
            FilledButton(onPressed: onAction, child: Text(label)),
          ],
        ],
      ),
    );
  }
}

/// The large round camera button, with its name printed underneath.
class ShutterButton extends StatelessWidget {
  const ShutterButton({
    super.key,
    required this.label,
    required this.onPressed,
  });
  final String label;

  /// Null while a photo is being taken.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: InkWell(
        onTap: onPressed,
        onTapDown: onPressed == null ? null : (_) => Haptics.pressed(),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Column(
            children: [
              Container(
                width: 76,
                height: 76,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: mango,
                  ),
                  child: onPressed == null
                      ? const Padding(
                          padding: EdgeInsets.all(18),
                          child: CircularProgressIndicator(
                            color: ink,
                            strokeWidth: 3,
                          ),
                        )
                      : const Icon(
                          Icons.camera_alt_rounded,
                          color: ink,
                          size: 30,
                        ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Corner marks showing which part of the photo is kept.
class CropCorners extends StatelessWidget {
  const CropCorners({super.key});

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(painter: _Corners(), child: SizedBox.expand());
}

class _Corners extends CustomPainter {
  const _Corners();

  @override
  void paint(Canvas canvas, Size size) {
    const arm = 34.0, bend = 16.0;
    final path = Path();
    for (final (x, y, dx, dy) in [
      (0.0, 0.0, 1, 1),
      (size.width, 0.0, -1, 1),
      (0.0, size.height, 1, -1),
      (size.width, size.height, -1, -1),
    ]) {
      path
        ..moveTo(x, y + arm * dy)
        ..lineTo(x, y + bend * dy)
        ..quadraticBezierTo(x, y, x + bend * dx, y)
        ..lineTo(x + arm * dx, y);
    }
    // A dark edge keeps the marks visible on a white label.
    for (final (width, color) in [
      (7.0, const Color(0x73000000)),
      (4.0, Colors.white),
    ]) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_Corners old) => false;
}

/// A bright line passing over the photo while its label is read. It stays
/// still when the phone asks for less movement. The rows it crosses are felt
/// as clicks when [felt] is true.
class ReadingSweep extends StatefulWidget {
  const ReadingSweep({super.key, this.felt = true});
  final bool felt;

  @override
  State<ReadingSweep> createState() => _ReadingSweepState();
}

class _ReadingSweepState extends State<ReadingSweep>
    with SingleTickerProviderStateMixin {
  late final sweep = AnimationController(vsync: this, duration: Haptics.pass)
    ..addStatusListener(feel);
  int passes = 0;

  /// The direction changes each time the line turns.
  void feel(AnimationStatus status) {
    if (status.isAnimating && widget.felt) Haptics.scanning(passes++);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      sweep.stop();
    } else if (!sweep.isAnimating) {
      sweep.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    sweep.dispose();
    Haptics.stopScanning();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AnimatedBuilder(
      animation: sweep,
      builder: (_, child) => Align(
        alignment: Alignment(
          0,
          Haptics.passCurve.transform(sweep.value) * 2 - 1,
        ),
        child: child,
      ),
      child: Container(
        height: 4,
        decoration: const BoxDecoration(
          color: mango,
          boxShadow: [
            BoxShadow(
              color: Color(0x99ffb81f),
              blurRadius: 24,
              spreadRadius: 8,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Swells and then lands once [done], together with [Haptics.resultReady].
class Stamp extends StatefulWidget {
  const Stamp({super.key, required this.done, required this.child});
  final bool done;
  final Widget child;

  @override
  State<Stamp> createState() => _StampState();
}

class _StampState extends State<Stamp> with SingleTickerProviderStateMixin {
  static const landing = Duration(milliseconds: 90);
  late final move = AnimationController(
    vsync: this,
    duration: Haptics.buildUp + landing,
  );
  late final size = TweenSequence([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.14,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: Haptics.buildUp.inMilliseconds.toDouble(),
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.14,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeIn)),
      weight: landing.inMilliseconds.toDouble(),
    ),
  ]).animate(move);

  @override
  void didUpdateWidget(Stamp old) {
    super.didUpdateWidget(old);
    if (widget.done && !old.done && !MediaQuery.disableAnimationsOf(context)) {
      move.forward(from: 0);
    }
  }

  @override
  void dispose() {
    move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
    scale: size,
    alignment: Alignment.centerLeft,
    child: widget.child,
  );
}

/// How loud the voice is, as bars.
class VoiceWave extends StatelessWidget {
  const VoiceWave({super.key, required this.level});

  /// From 0 to 1.
  final double level;

  static const _shape = [.35, .6, .9, .55, 1.0, .7, .45, .8, .5];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: 22,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < 27; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 3,
              height: 4 + 18 * level.clamp(0, 1) * _shape[i % _shape.length],
              decoration: BoxDecoration(
                color: leaf,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    ),
  );
}
