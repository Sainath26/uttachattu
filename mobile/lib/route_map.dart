import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'diary_look.dart';
import 'look.dart';
import 'track.dart';

/// Whether routes are drawn on a map. Null until the person has chosen, because
/// the map service sees which area is asked for.
class MapChoice {
  static final on = ValueNotifier<bool?>(null);

  static Future<void> load() async =>
      on.value = (await SharedPreferences.getInstance()).getBool('map');

  static Future<void> set(bool value) async {
    on.value = value;
    await (await SharedPreferences.getInstance()).setBool('map', value);
  }

  static Future<void> ask(BuildContext context, Diary diary) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  diary.tr('mapTitle'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  diary.tr('mapText'),
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: () {
                    unawaited(set(true));
                    Navigator.pop(context);
                  },
                  child: Text(diary.tr('mapShow')),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () {
                    unawaited(set(false));
                    Navigator.pop(context);
                  },
                  child: Text(diary.tr('mapLine')),
                ),
              ],
            ),
          ),
        ),
      );
}

/// A route on a map, or as a plain line where there is no map.
class RouteMap extends StatelessWidget {
  const RouteMap({
    super.key,
    required this.diary,
    required this.sections,
    this.dark = false,
    this.live = false,
    this.here,
  });
  final Diary diary;
  final List<List<Spot>> sections;
  final bool dark;

  /// Follows the latest place instead of showing the whole route.
  final bool live;

  /// Where the phone is, before anything is recorded.
  final (double lat, double lon)? here;

  /// Android's map cannot be drawn in a test.
  static final _testing =
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: MapChoice.on,
    builder: (context, on, _) {
      final known = here != null || sections.any((part) => part.isNotEmpty);
      return Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: RoutePainter(sections, dark: dark)),
          if (on == true && known && !_testing)
            _Map(sections: sections, dark: dark, live: live, here: here),
          if (on == null)
            Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: FilledButton.icon(
                  onPressed: () => unawaited(MapChoice.ask(context, diary)),
                  icon: const Icon(Icons.map_outlined, size: 20),
                  label: Text(diary.tr('mapShow')),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _Map extends StatefulWidget {
  const _Map({
    required this.sections,
    required this.dark,
    required this.live,
    required this.here,
  });
  final List<List<Spot>> sections;
  final bool dark;
  final bool live;
  final (double lat, double lon)? here;

  @override
  State<_Map> createState() => _MapState();
}

class _MapState extends State<_Map> {
  MapLibreMapController? map;
  bool drawn = false; // the style has loaded, so the line can be added
  int shown = -1;

  int get size => widget.sections.fold(0, (sum, part) => sum + part.length);

  LatLng get last {
    final spot = widget.sections.expand((part) => part).lastOrNull;
    if (spot != null) return LatLng(spot.lat, spot.lon);
    return LatLng(widget.here!.$1, widget.here!.$2);
  }

  Map<String, Object> get route => {
    'type': 'FeatureCollection',
    'features': [
      for (final part in widget.sections)
        if (part.length > 1)
          {
            'type': 'Feature',
            'properties': <String, Object>{},
            'geometry': {
              'type': 'LineString',
              'coordinates': [
                for (final spot in part) [spot.lon, spot.lat],
              ],
            },
          },
    ],
  };

  Map<String, Object> get place => {
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'properties': <String, Object>{},
        'geometry': {
          'type': 'Point',
          'coordinates': [last.longitude, last.latitude],
        },
      },
    ],
  };

  @override
  void didUpdateWidget(_Map old) {
    super.didUpdateWidget(old);
    if (widget.live) unawaited(follow());
  }

  Future<void> draw() async {
    final active = map;
    if (active == null || !mounted) return;
    try {
      await active.addGeoJsonSource('route', route);
      await active.addLineLayer(
        'route',
        'route-edge',
        LineLayerProperties(
          lineColor: widget.dark ? '#0e1311' : '#ffffff',
          lineWidth: 10,
          lineCap: 'round',
          lineJoin: 'round',
        ),
      );
      await active.addLineLayer(
        'route',
        'route-line',
        LineLayerProperties(
          lineColor: widget.dark ? '#ffb81f' : '#123c2f',
          lineWidth: 5.5,
          lineCap: 'round',
          lineJoin: 'round',
        ),
      );
      await active.addGeoJsonSource('place', place);
      await active.addCircleLayer(
        'place',
        'place-dot',
        const CircleLayerProperties(
          circleRadius: 8,
          circleColor: '#ffb81f',
          circleStrokeColor: '#ffffff',
          circleStrokeWidth: 3,
        ),
      );
      drawn = true;
      if (!widget.live) await whole();
    } catch (error) {
      debugPrint('Route could not be drawn on the map: $error');
    }
  }

  Future<void> follow() async {
    final active = map;
    if (active == null || !drawn || size == shown) return;
    shown = size;
    try {
      await active.setGeoJsonSource('route', route);
      await active.setGeoJsonSource('place', place);
      await active.animateCamera(CameraUpdate.newLatLng(last));
    } catch (error) {
      debugPrint('Map did not follow: $error');
    }
  }

  Future<void> whole() async {
    final spots = widget.sections.expand((part) => part);
    if (spots.isEmpty) return;
    double of(
      double Function(Spot spot) read,
      double Function(double, double) pick,
    ) => spots.map(read).reduce(pick);
    // A little room, so that a very short route is not shown at street level.
    const room = .0006;
    await map?.moveCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(
            of((spot) => spot.lat, math.min) - room,
            of((spot) => spot.lon, math.min) - room,
          ),
          northeast: LatLng(
            of((spot) => spot.lat, math.max) + room,
            of((spot) => spot.lon, math.max) + room,
          ),
        ),
        left: 28,
        top: 28,
        right: 28,
        bottom: 28,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ExcludeSemantics(
        child: MapLibreMap(
          styleString:
              'https://tiles.openfreemap.org/styles/${widget.dark ? 'dark' : 'liberty'}',
          initialCameraPosition: CameraPosition(target: last, zoom: 15.5),
          onMapCreated: (created) => map = created,
          onStyleLoadedCallback: () => unawaited(draw()),
          compassEnabled: false,
          rotateGesturesEnabled: false,
          tiltGesturesEnabled: false,
          // The credit is printed below instead of behind a button.
          attributionEnabled: false,
          foregroundLoadColor: widget.dark ? night : pale,
          // Zooming with two fingers, while one finger still moves the page.
          gestureRecognizers: {
            Factory<ScaleGestureRecognizer>(ScaleGestureRecognizer.new),
          },
        ),
      ),
      Align(
        alignment: Alignment.bottomLeft,
        child: Container(
          color: widget.dark
              ? const Color(0xb30e1311)
              : const Color(0xccffffff),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(
            'OpenFreeMap © OpenMapTiles · Data from OpenStreetMap',
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: 10,
              height: 1.3,
              color: widget.dark ? Colors.white70 : soft,
            ),
          ),
        ),
      ),
    ],
  );
}

/// The shape of a route without a map, fitted into the space.
class RoutePainter extends CustomPainter {
  RoutePainter(this.sections, {this.dark = false})
    : length = sections.fold(0, (sum, part) => sum + part.length);
  final List<List<Spot>> sections;
  final bool dark;
  final int length; // the lists grow in place, so this tells a new state apart

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = dark ? const Color(0xff161e1a) : pale,
    );
    final spots = sections.expand((part) => part).toList();
    if (spots.isEmpty) return;
    // A degree east is shorter than one north, by the cosine of the latitude.
    final squeeze = math.cos(spots.first.lat * math.pi / 180);
    Offset flat(Spot spot) => Offset(spot.lon * squeeze, -spot.lat);
    var box = Rect.fromPoints(flat(spots.first), flat(spots.first));
    for (final spot in spots) {
      box = box.expandToInclude(Rect.fromPoints(flat(spot), flat(spot)));
    }
    const edge = 28.0, least = .0005;
    final scale = math.min(
      math.max(size.width - edge * 2, 1) / math.max(box.width, least),
      math.max(size.height - edge * 2, 1) / math.max(box.height, least),
    );
    Offset place(Spot spot) =>
        size.center(Offset.zero) + (flat(spot) - box.center) * scale;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = dark ? mango : leaf;
    for (final part in sections) {
      if (part.length < 2) continue;
      final path = Path()..moveTo(place(part.first).dx, place(part.first).dy);
      for (final spot in part.skip(1)) {
        path.lineTo(place(spot).dx, place(spot).dy);
      }
      canvas.drawPath(path, line);
    }
    for (final (spot, color) in [
      (spots.first, dark ? Colors.white : soft),
      (spots.last, mango),
    ]) {
      canvas
        ..drawCircle(place(spot), 8, Paint()..color = Colors.white)
        ..drawCircle(place(spot), 5.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(RoutePainter old) =>
      old.length != length || old.dark != dark || old.sections != sections;
}
