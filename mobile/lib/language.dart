import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'haptics.dart';
import 'look.dart';

/// The first letter people learn to read, so that each language is found
/// without reading its name.
const _letters = {
  'en-IN': 'A',
  'ta-IN': 'அ',
  'te-IN': 'అ',
  'hi-IN': 'अ',
  'kn-IN': 'ಅ',
};

/// Opens the list of languages. Null when it is closed without a choice.
Future<String?> pickLanguage(BuildContext context, String locale) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => LanguageSheet(locale: locale),
    );

/// The language in use, on the mango header.
class LanguageButton extends StatelessWidget {
  const LanguageButton({
    super.key,
    required this.locale,
    required this.onPressed,
    this.small = false,
  });
  final String locale;
  final VoidCallback? onPressed;

  /// Only the letter, without the name.
  final bool small;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: wording(locale, 'language'),
    child: Semantics(
      button: true,
      enabled: onPressed != null,
      label: '${wording(locale, 'language')}, ${languages[locale]}',
      excludeSemantics: true,
      onTap: onPressed,
      child: InkWell(
        onTap: onPressed,
        customBorder: const StadiumBorder(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: EdgeInsets.fromLTRB(4, 4, small ? 4 : 14, 4),
              decoration: const ShapeDecoration(
                color: Colors.white,
                shape: StadiumBorder(),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Letter(locale, size: 30, selected: true),
                  if (!small) ...[
                    const SizedBox(width: 8),
                    Text(
                      languages[locale]!,
                      style: Theme.of(
                        context,
                      ).textTheme.labelLarge?.copyWith(color: ink),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Letter extends StatelessWidget {
  const _Letter(this.locale, {required this.size, required this.selected});
  final String locale;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: size / 2,
    backgroundColor: selected ? leaf : pale,
    child: MediaQuery.withNoTextScaling(
      child: Text(
        _letters[locale]!,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontSize: size * .54,
          height: 1.2,
          color: selected ? mango : leaf,
        ),
      ),
    ),
  );
}

class LanguageSheet extends StatelessWidget {
  const LanguageSheet({super.key, required this.locale});
  final String locale;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(wording(locale, 'language'), style: text.titleLarge),
            ),
            const SizedBox(height: 12),
            for (final entry in languages.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: row(context, entry.key, entry.value),
              ),
          ],
        ),
      ),
    );
  }

  Widget row(BuildContext context, String key, String name) {
    final selected = key == locale;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? pale : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: selected ? leaf : Colors.transparent,
            width: 2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            Haptics.choice();
            Navigator.pop(context, key);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                _Letter(key, size: 42, selected: selected),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (selected) const Icon(Icons.check_circle, color: leaf),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
