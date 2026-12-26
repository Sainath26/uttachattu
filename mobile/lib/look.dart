import 'package:material_ui/material_ui.dart';

/// Shared look of the app. Colours never rate a food: green is only the brand,
/// and amber only marks something the label left unclear.
const paper = Color(0xfff5f8f0);
const _line = Color(0xffdfe7da);

final appTheme = () {
  final colors = ColorScheme.fromSeed(
    seedColor: const Color(0xff1f6b45),
    primary: const Color(0xff1f6b45),
  );
  const large = Size(48, 52);
  final rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
  );
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: paper,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: large, shape: rounded),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: large, shape: rounded),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      side: const BorderSide(color: _line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: paper,
      showDragHandle: true,
    ),
  );
}();

/// A white card, with an optional icon and heading.
class Panel extends StatelessWidget {
  const Panel({super.key, this.icon, this.title, required this.children});
  final IconData? icon;
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: _line),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title case final heading?) ...[
                Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, color: theme.colorScheme.primary),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          heading,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              ...children,
            ],
          ),
        ),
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
      NoticeKind.info => (
        const Color(0xffe6efe0),
        const Color(0xff2b3a2f),
        Icons.info_outline,
      ),
      NoticeKind.unclear => (
        const Color(0xfffff1d0),
        const Color(0xff553d00),
        Icons.help_outline,
      ),
      NoticeKind.problem => (
        colors.errorContainer,
        colors.onErrorContainer,
        Icons.error_outline,
      ),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: back,
        borderRadius: BorderRadius.circular(16),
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
