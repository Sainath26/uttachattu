import 'package:material_ui/material_ui.dart';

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

final appTheme = () {
  final colors = ColorScheme.fromSeed(seedColor: leaf).copyWith(
    primary: leaf,
    onPrimary: Colors.white,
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
  final text = base.textTheme;
  return base.copyWith(
    scaffoldBackgroundColor: paper,
    textTheme: text.copyWith(
      headlineSmall: text.headlineSmall?.copyWith(
        fontSize: 27,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: ink,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontWeight: FontWeight.w600,
        height: 1.35,
      ),
      bodyLarge: text.bodyLarge?.copyWith(fontSize: 17, height: 1.45),
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 15, height: 1.45),
      bodySmall: text.bodySmall?.copyWith(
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
    chipTheme: ChipThemeData(
      backgroundColor: Colors.transparent,
      selectedColor: leaf,
      checkmarkColor: Colors.white,
      labelStyle: label.copyWith(
        fontSize: 15,
        color: WidgetStateColor.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? Colors.white : ink,
        ),
      ),
      side: const BorderSide(color: ink, width: 1.2),
      shape: const StadiumBorder(),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: paper,
      showDragHandle: true,
    ),
  );
}();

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
    canvas.drawRect(Offset.zero & size, Paint()..color = mango);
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

/// One part of the page, closed by a thin line. With [highlight] it is a pale
/// amber box instead, as for allergens.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    this.icon,
    this.title,
    this.highlight = false,
    required this.children,
  });
  final IconData? icon;
  final String? title;
  final bool highlight;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = highlight ? amberInk : soft;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: highlight
          ? const EdgeInsets.fromLTRB(16, 12, 16, 14)
          : const EdgeInsets.only(top: 2, bottom: 16),
      decoration: highlight
          ? BoxDecoration(color: amber, borderRadius: BorderRadius.circular(14))
          : const BoxDecoration(
              border: Border(bottom: BorderSide(color: line)),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final heading?) ...[
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, color: quiet, size: 20),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      heading,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: quiet,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],
          ...children,
        ],
      ),
    );
  }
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
      NoticeKind.info => (const Color(0xffe3eddf), ink, Icons.info_outline),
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
        borderRadius: BorderRadius.circular(14),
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
                  border: Border.all(
                    color: theme.colorScheme.primary,
                    width: 3,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.colorScheme.primary,
                  ),
                  child: onPressed == null
                      ? const Padding(
                          padding: EdgeInsets.all(18),
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 3,
                          ),
                        )
                      : const Icon(
                          Icons.camera_alt_rounded,
                          color: Colors.white,
                          size: 30,
                        ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelLarge,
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
