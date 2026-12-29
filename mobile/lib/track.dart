import 'dart:math' as math;

/// One place on a route. [moved] is the time spent moving when it was reached.
typedef Spot = ({double lat, double lon, Duration moved, double metres});

/// A stretch between two marks, such as one kilometre.
typedef Stretch = ({double metres, Duration time});

/// Metres between two places on the ground.
double metresBetween(double lat1, double lon1, double lat2, double lon2) {
  const radius = 6371008.8, turn = math.pi / 180;
  final a =
      math.pow(math.sin((lat2 - lat1) * turn / 2), 2) +
      math.cos(lat1 * turn) *
          math.cos(lat2 * turn) *
          math.pow(math.sin((lon2 - lon1) * turn / 2), 2);
  return 2 * radius * math.asin(math.sqrt(a));
}

/// Adds up a recording from the lines the Android service writes:
/// `h,start,kind`, `p,time,lat,lon,height,accuracy`, `s,time` for a pause and
/// `r,time` when it goes on. Times are in milliseconds.
///
/// Phones report places that are a little off, and sometimes far off. A place
/// that is too vague or too far to have been reached is left out, and so are
/// moves small enough to be the error itself.
class Track {
  Track();
  factory Track.of(String text) => Track()..read(text);

  /// Vaguer than this, in metres, a place says too little.
  static const vague = 25.0;

  /// Faster than this, in metres a second, is an error and not a person.
  static const _fastest = {'walk': 5.0, 'run': 11.0, 'ride': 28.0};

  String kind = 'walk';
  DateTime? start;

  /// Parts of the route. A pause starts a new one, so the gap is not counted.
  final List<List<Spot>> sections = [];
  double metres = 0;
  bool paused = false;

  /// The latest reported accuracy in metres, also of a place left out.
  double? accuracy;

  Duration _done = Duration.zero; // before the current stretch
  int? _since; // when the current stretch began
  int _last = 0; // the time of the latest line
  int _odd = 0; // places left out in a row for being too far
  int _spotAt = 0;
  bool _fresh = true; // the next place starts a new part
  final List<double> _heights = [];
  String _rest = '';

  bool get isEmpty => sections.isEmpty;

  /// Time spent moving up to [now], or to the last line when it is left out.
  Duration moving([DateTime? now]) {
    if (_since == null) return _done;
    final until = math.max(now?.millisecondsSinceEpoch ?? _last, _since!);
    return _done + Duration(milliseconds: until - _since!);
  }

  /// Adds more of the file. It may stop in the middle of a line.
  void read(String text) {
    final lines = (_rest + text).split('\n');
    _rest = lines.removeLast();
    lines.forEach(_line);
  }

  void _line(String line) {
    final part = line.trim().split(',');
    final at = part.length < 2 ? null : int.tryParse(part[1]);
    if (at == null) return;
    switch (part[0]) {
      case 'h':
        start = DateTime.fromMillisecondsSinceEpoch(at);
        if (part.length > 2) kind = part[2];
        _since = _last = at;
      case 's' when !paused:
        _last = math.max(_last, at);
        _done = moving();
        _since = null;
        paused = _fresh = true;
      case 'r' when paused:
        _since = _last = at;
        paused = false;
      case 'p' when part.length >= 6:
        final lat = double.tryParse(part[2]), lon = double.tryParse(part[3]);
        if (lat == null || lon == null || paused) return;
        _last = math.max(_last, at);
        accuracy = double.tryParse(part[5]);
        _place(at, lat, lon, double.tryParse(part[4]), accuracy ?? 99);
    }
  }

  void _place(int at, double lat, double lon, double? height, double error) {
    if (error > vague) return;
    if (_fresh) {
      _fresh = false;
      sections.add([]);
    } else {
      final last = sections.last.last;
      final far = metresBetween(last.lat, last.lon, lat, lon);
      if (far < math.max(4, error * .4)) return;
      final seconds = math.max(1, at - _spotAt) / 1000;
      if (far / seconds > (_fastest[kind] ?? 28)) {
        // Several in a row mean that the place before them was the wrong one.
        if (++_odd < 5) return;
        sections.add([]);
      } else {
        metres += far;
      }
    }
    _odd = 0;
    _spotAt = at;
    if (height != null) _heights.add(height);
    sections.last.add((
      lat: lat,
      lon: lon,
      moved: moving(DateTime.fromMillisecondsSinceEpoch(at)),
      metres: metres,
    ));
  }

  /// Metres climbed, or null without heights. Heights from GPS jump about, so
  /// they are averaged, and a rise counts once it is more than a few metres.
  double? get climb {
    if (_heights.length < 10) return null;
    const reach = 5, least = 4.0;
    final smooth = [
      for (var i = 0; i < _heights.length; i++)
        () {
          final near = _heights.sublist(
            math.max(0, i - reach),
            math.min(_heights.length, i + reach + 1),
          );
          return near.reduce((a, b) => a + b) / near.length;
        }(),
    ];
    var low = smooth.first, high = smooth.first, up = 0.0;
    for (final height in smooth) {
      if (height > high) {
        high = height;
      } else if (high - height > least) {
        if (high - low > least) up += high - low;
        low = high = height;
      }
      if (high - low <= least && height < low) low = high = height;
    }
    return high - low > least ? up + high - low : up;
  }

  /// Time for each stretch of [length] metres. The last one may be shorter.
  List<Stretch> splits(double length) {
    final found = <Stretch>[];
    var mark = length;
    var before = Duration.zero;
    Spot? last;
    for (final spot in sections.expand((part) => part)) {
      while (last != null && spot.metres >= mark) {
        final share = (mark - last.metres) / (spot.metres - last.metres);
        final at = last.moved + (spot.moved - last.moved) * share;
        found.add((metres: length, time: at - before));
        before = at;
        mark += length;
      }
      last = spot;
    }
    final rest = metres - (mark - length);
    if (last != null && rest >= 50) {
      found.add((metres: rest, time: last.moved - before));
    }
    return found;
  }
}

/// Minutes and seconds for a kilometre, such as 6:05. Null until it is known.
String? paceText(double metres, Duration moving) {
  if (metres < 50 || moving.inSeconds < 1) return null;
  final seconds = (moving.inMilliseconds / metres).round();
  if (seconds >= 3600) return null;
  return '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';
}

String? speedText(double metres, Duration moving) =>
    metres < 50 || moving.inSeconds < 1
    ? null
    : (metres * 3600 / moving.inMilliseconds).toStringAsFixed(1);

String kmText(double metres) => (metres / 1000).toStringAsFixed(2);
