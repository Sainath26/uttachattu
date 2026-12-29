import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'look.dart';

/// Brings the panel up from the bottom edge, unless the phone asks for less
/// movement.
class SlideUp extends StatelessWidget {
  const SlideUp({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 1, end: 0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260),
    curve: Curves.easeOutCubic,
    builder: (_, down, child) =>
        FractionalTranslation(translation: Offset(0, down), child: child),
    child: child,
  );
}

/// The three ways to open the panel without going to the app.
class QuickAccessSheet extends StatefulWidget {
  const QuickAccessSheet({super.key, required this.locale});
  final String locale;

  @override
  State<QuickAccessSheet> createState() => _QuickAccessSheetState();
}

class _QuickAccessSheetState extends State<QuickAccessSheet> {
  static const _host = MethodChannel('uttachathu/host');

  /// Ways this phone could not start, so they are done by hand.
  final byHand = <String>{};

  Future<void> start(String way) async {
    var started = false;
    try {
      started = await _host.invokeMethod<bool>(way) ?? false;
    } catch (_) {
      // Explained in the same way as a phone that does not offer it.
    }
    if (mounted && !started) setState(() => byHand.add(way));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String tr(String key) => wording(widget.locale, key);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('quickTitle'), style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(tr('quickWhy'), style: theme.textTheme.bodyMedium),
            const SizedBox(height: 16),
            for (final (way, icon, title, how, hand) in [
              (
                'powerButton',
                Icons.power_settings_new,
                'quickPower',
                'quickPowerHow',
                'quickPowerHow',
              ),
              (
                'addWidget',
                Icons.widgets_outlined,
                'quickWidget',
                'quickWidgetHow',
                'quickWidgetHand',
              ),
              (
                'addTile',
                Icons.dashboard_customize_outlined,
                'quickTile',
                'quickTileHow',
                'quickTileHand',
              ),
            ])
              Panel(
                icon: icon,
                title: tr(title),
                children: [
                  Text(
                    tr(byHand.contains(way) ? hand : how),
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (!byHand.contains(way)) ...[
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () => start(way),
                      child: Text(tr('setUp')),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}
