import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'haptics.dart';
import 'look.dart';

/// Hands a picture to Android's share screen, where the shopper picks the app
/// and the person. The app itself sends nothing.
Future<void> shareImage(Uint8List png) => const MethodChannel(
  'uttachathu/host',
).invokeMethod<void>('shareImage', {'png': png});

typedef ShareLine = ({String title, String text, bool highlight});

/// The picture exactly as it will be shared, with the button to share it.
class ShareSheet extends StatefulWidget {
  const ShareSheet({
    super.key,
    required this.locale,
    required this.lines,
    this.headline,
  });
  final String locale;

  /// Sugar in the whole pack, when the pack size is known.
  final ({String title, String amount, String basis})? headline;
  final List<ShareLine> lines;

  @override
  State<ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<ShareSheet> {
  final picture = GlobalKey();
  bool working = false;
  bool failed = false;

  String tr(String key) => wording(widget.locale, key);

  Future<void> share() async {
    setState(() {
      working = true;
      failed = false;
    });
    try {
      final box =
          picture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      // A very long ingredients list must still fit in one picture.
      final scale = min(3.0, 4096 / box.size.height);
      final drawn = await box.toImage(pixelRatio: scale);
      try {
        final data = await drawn.toByteData(format: ui.ImageByteFormat.png);
        await shareImage(data!.buffer.asUint8List());
      } finally {
        drawn.dispose();
      }
      if (mounted) Navigator.pop(context);
    } catch (error) {
      debugPrint('Sharing failed: $error');
      if (mounted) {
        Haptics.failed();
        setState(() => failed = true);
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: RepaintBoundary(key: picture, child: card(theme)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (failed)
                  NoticeBox(kind: NoticeKind.problem, text: tr('error')),
                Text(tr('sharePrivate'), style: theme.textTheme.bodySmall),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: working ? null : share,
                  icon: const Icon(Icons.share_outlined),
                  label: Text(tr('share')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget card(ThemeData theme) => ColoredBox(
    color: paper,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ColoredBox(
          color: mango,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              'Uttachathu',
              style: TextStyle(
                color: ink,
                fontWeight: FontWeight.w700,
                fontSize: 22,
              ),
            ),
          ),
        ),
        const PacketEdge(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.headline case final sugar?)
                Panel(
                  children: [
                    Text(sugar.title, style: theme.textTheme.titleMedium),
                    Text(
                      sugar.amount,
                      style: theme.textTheme.displayMedium?.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(sugar.basis, style: theme.textTheme.bodyMedium),
                  ],
                ),
              for (final line in widget.lines)
                Panel(
                  title: line.title,
                  highlight: line.highlight,
                  children: [Text(line.text, style: theme.textTheme.bodyLarge)],
                ),
              Text(tr('shareCheck'), style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ],
    ),
  );
}
