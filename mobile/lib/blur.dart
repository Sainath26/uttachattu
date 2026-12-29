import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as image;

/// Above this, small print is hard to read. Chosen on synthetic labels, where
/// sharp print measures about 2, slightly soft print up to 5, and print too
/// blurred to read 6 or more. Not yet checked against many real photos.
const blurLimit = 5.8;

bool isBlurry(image.Image photo) => edgeWidth(photo) > blurLimit;

/// Below this average light, a blurred photo is better taken again with the
/// phone's light on than with a steadier hand.
const dimLimit = 70.0;

/// Below this, small print is lost even in a sharp photo. Synthetic labels were
/// read in full at 26 and not at 14.
const darkLimit = 20.0;

/// The average light in a photo, from 0 to 255.
double lightIn(image.Image photo) {
  var total = 0, count = 0;
  for (var y = 0; y < photo.height; y += 16) {
    for (var x = 0; x < photo.width; x += 16) {
      final pixel = photo.getPixel(x, y);
      total += (pixel.r * 299 + pixel.g * 587 + pixel.b * 114) ~/ 1000;
      count++;
    }
  }
  return count == 0 ? 255 : total / count;
}

/// How many pixels a typical edge takes to go from light to dark, in the worse
/// of the two directions, because a shaken photo is blurred in only one.
///
/// Returns 0 when there are too few edges to judge, as on a plain picture.
double edgeWidth(image.Image photo) {
  final width = photo.width, height = photo.height;
  final light = Uint8List(width * height);
  var at = 0;
  for (final pixel in photo) {
    light[at++] = (pixel.r * 299 + pixel.g * 587 + pixel.b * 114) ~/ 1000;
  }
  return max(
    _along(light, lines: height, length: width, line: width, step: 1),
    _along(light, lines: width, length: height, line: 1, step: width),
  );
}

double _along(
  Uint8List light, {
  required int lines,
  required int length,
  required int line,
  required int step,
}) {
  const reach = 10, every = 3;
  if (length <= 2 * reach) return 0;

  /// Calls [found] with the change in light across a short stretch.
  void scan(void Function(int start, int change) found) {
    for (var row = 0; row < lines; row += every) {
      final base = row * line;
      for (var x = 0; x + 2 * reach < length; x += 2) {
        final start = base + x * step;
        found(start, (light[start + 2 * reach * step] - light[start]).abs());
      }
    }
  }

  // Only strong edges count, so paper grain and shadows are left out.
  final changes = List.filled(256, 0);
  var total = 0;
  scan((_, change) {
    changes[change]++;
    total++;
  });
  var strongest = 255;
  for (var seen = changes[255]; strongest > 0 && seen < total * .01;) {
    seen += changes[--strongest];
  }
  final limit = max(24, strongest ~/ 2);

  final widths = List.filled(1024, 0); // in tenths of a pixel
  var edges = 0;
  scan((start, change) {
    if (change < limit) return;
    var steepest = 1;
    for (var i = 1; i < 2 * reach; i++) {
      final here = start + i * step;
      steepest = max(steepest, (light[here + step] - light[here - step]).abs());
    }
    widths[min(1023, change * 20 ~/ steepest)]++;
    edges++;
  });
  if (edges < 500) return 0;
  var middle = 0;
  for (var seen = widths[0]; seen < edges / 2;) {
    seen += widths[++middle];
  }
  return middle / 10;
}
