import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:uttachathu/api.dart';
import 'package:uttachathu/copy.dart';
import 'package:uttachathu/main.dart';
import 'package:uttachathu/pack_view.dart';

void main() {
  test('crop excludes the outer edge and can be decoded as JPEG', () {
    final source = image.Image(width: 100, height: 200);
    final cropped = image.decodeJpg(cleanCrop(image.encodeJpg(source)))!;
    expect(cropped.width, 90);
    expect(cropped.height, 180);
  });

  test('the main action is available in Tamil and Telugu', () {
    expect(wording('ta-IN', 'captureAction'), 'படம் எடு');
    expect(wording('te-IN', 'captureAction'), 'ఫోటో తీయండి');
  });

  test('long photos are reduced to 2,400 pixels', () {
    final source = image.Image(width: 900, height: 4000);
    final cropped = image.decodeJpg(cleanCrop(image.encodeJpg(source)))!;
    expect(cropped.height, 2400);
    expect(cropped.width, 540);
  });

  test('every language has every phrase', () {
    final english = words['en-IN']!;
    expect(words.keys, languages.keys);
    for (final MapEntry(key: locale, value: phrases) in words.entries) {
      expect(phrases.keys.toSet(), english.keys.toSet(), reason: locale);
      expect(phrases.values.every((text) => text.trim().isNotEmpty), isTrue);
      if (locale != 'en-IN') {
        final copied = [
          for (final key in phrases.keys)
            if (phrases[key] == english[key]) key,
        ];
        expect(copied, isEmpty, reason: locale);
      }
    }
  });

  test('the list shows one row per nutrient, per 100 first', () {
    Record row(String kind, String unit) => {
      'nutrientId': 'energy',
      'basisKind': kind,
      'unit': unit,
    };
    final rows = mainRows([
      row('serve', 'kcal'),
      row('quantity', 'kJ'),
      row('quantity', 'kcal'),
    ]);
    expect(rows, [row('quantity', 'kcal')]);
  });
}
