import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:uttachathu/copy.dart';
import 'package:uttachathu/main.dart';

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
}
