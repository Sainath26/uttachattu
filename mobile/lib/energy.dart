import 'api.dart';

/// Every calorie formula, with no screen or storage. All results are estimates.

/// A profile from the day it was entered. Later ones do not change past days.
class Body {
  const Body({
    required this.male,
    required this.born,
    required this.cm,
    required this.kg,
    required this.from,
  });
  final bool male;
  final int born;
  final int cm;
  final double kg;

  /// The first day it counts for, as yyyy-mm-dd.
  final String from;

  int ageIn(int year) => year - born;

  /// The formula was made from adults, so nothing is worked out below 18.
  bool adultOn(String day) => ageIn(int.parse(day.substring(0, 4))) >= 18;

  /// Mifflin-St Jeor (1990): what the body uses in a day at rest.
  double restOn(String day) =>
      10 * kg +
      6.25 * cm -
      5 * ageIn(int.parse(day.substring(0, 4))) +
      (male ? 5 : -161);
}

/// A local date as yyyy-mm-dd, so that time zones cannot move it.
String dayOf(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-'
    '${time.month.toString().padLeft(2, '0')}-'
    '${time.day.toString().padLeft(2, '0')}';

DateTime dateOf(String day) => DateTime.parse(day);

/// Activities followed by GPS.
const tracked = ['walk', 'run', 'ride'];

/// METs by speed in km/h, from the 2024 Adult Compendium of Physical
/// Activities. Each value sits at the middle of its printed range of mph.
const _mph = 1.609344;
const _speeds = <String, List<(double, double)>>{
  'walk': [
    (0, 2.3),
    (1.5, 2.3), // 17151
    (2.2, 2.8), // 17152
    (2.5, 3.0), // 17170
    (3.1, 3.8), // 17190
    (3.7, 4.8), // 17200
    (4.2, 5.5), // 17220
    (4.7, 7.0), // 17230
    (5.25, 8.5), // 17231
  ],
  'run': [
    (0, 3.3),
    (3.15, 3.3), // 12026
    (4.1, 6.5), // 12028
    (4.55, 7.8), // 12029
    (5.1, 8.5), // 12030
    (5.65, 9.0), // 12045
    (6.15, 9.3), // 12050
    (6.7, 10.5), // 12060
    (7, 11.0), // 12070
    (7.5, 11.8), // 12080
    (8, 12.0), // 12090
    (8.6, 12.5), // 12100
    (9, 13.0), // 12110
    (10, 14.8), // 12120
    (11, 16.8), // 12130
    (12, 18.5), // 12132
  ],
  'ride': [
    (0, 3.5),
    (5.5, 3.5), // 01018
    (9.4, 5.8), // 01019
    (10.95, 6.8), // 01020
    (12.95, 8.0), // 01030
    (14.95, 10.0), // 01040
    (17.5, 12.0), // 01050
    (20, 16.8), // 01060
  ],
};

/// METs for what is added by hand: easy, steady and hard. Null where the
/// Compendium has no such level.
const levels = <String, List<double?>>{
  'gym': [3.5, 5.0, 6.0], // 02054, 02052, 02050
  'yoga': [2.3, null, 8.0], // 02175, 02153
  'swim': [5.8, 8.0, 9.8], // 18240, 18290, 18230
  'badminton': [5.5, 7.0, 9.0], // 15030, 15020, 15025
  'cricket': [null, 4.8, null], // 15150
  'football': [7.0, null, 9.5], // 15610, 15605
  'dance': [3.8, 4.5, 5.0], // 03070, 03078, 03010
  'walk': [2.8, 3.8, 4.8], // 17152, 17190, 17200
  'run': [6.5, 9.3, 11.0], // 12028, 12050, 12070
  'ride': [4.0, 6.8, 8.0], // 01010, 01020, 01030
};

/// The MET for a speed, read between the two nearest printed ones.
double metAt(String kind, double kmh) {
  final table = _speeds[kind]!;
  final speed = kmh / _mph;
  for (var i = 1; i < table.length; i++) {
    final (low, a) = table[i - 1];
    final (high, b) = table[i];
    if (speed <= high) return a + (b - a) * (speed - low) / (high - low);
  }
  return table.last.$2;
}

/// Calories used by an activity on top of resting, which is counted for the
/// whole day already. One MET is 1 kcal for each kg in an hour.
double burnt(double met, double kg, Duration moving) =>
    (met - 1) * kg * moving.inMilliseconds / Duration.millisecondsPerHour;

double burntMoving(String kind, double metres, Duration moving, double kg) {
  if (moving <= Duration.zero) return 0;
  final kmh = metres / 1000 / (moving.inMilliseconds / 3600000);
  return burnt(metAt(kind, kmh), kg, moving);
}

/// The energy printed on a label: [kcal] in every [per] of [unit], which is g,
/// ml or serving.
class PackEnergy {
  const PackEnergy(this.kcal, this.per, this.unit, {this.size});
  final double kcal;
  final double per;
  final String unit;

  /// The whole pack in [unit], when it was read.
  final double? size;

  double forAmount(double amount) => kcal * amount / per;

  /// Null when the label has no energy that can be used. It is never taken as 0.
  static PackEnergy? of(Record? result) {
    List<Record> rows(String key) =>
        ((result?[key] as List?) ?? []).cast<Record>();
    double? number(Object? text) => double.tryParse('${text ?? ''}');
    final packs = rows('packs');
    PackEnergy? best;
    var rank = 9;
    for (final fact in rows('nutrients')) {
      if (fact['nutrientId'] != 'energy') continue;
      final amount = number(fact['amount']);
      if (amount == null) continue;
      final joules = fact['unit'] == 'kJ';
      final per = number(fact['basisQuantity']);
      final sized = per != null && per > 0;
      final serving = fact['basisKind'] == 'serve';
      if (!sized && !serving) continue;
      // Per 100 first, then a serving of known size, then a bare serving.
      final order = (sized ? (serving ? 2 : 0) : 4) + (joules ? 1 : 0);
      if (order >= rank) continue;
      rank = order;
      final unit = sized ? '${fact['basisUnit']}' : 'serving';
      best = PackEnergy(
        joules ? amount / 4.184 : amount,
        sized ? per : 1,
        unit,
        size: packs.length == 1 && packs.single['unit'] == unit
            ? number(packs.single['quantity'])
            : null,
      );
    }
    return best;
  }
}

/// One day added up.
class DayTotal {
  const DayTotal({
    required this.day,
    this.body,
    this.eaten = 0,
    this.meals = 0,
    this.unknown = 0,
    this.moved = 0,
    this.activities = 0,
  });
  final String day;
  final Body? body;
  final double eaten;
  final int meals;

  /// Meals without calories. The day is then incomplete.
  final int unknown;
  final double moved;
  final int activities;

  double? get rest =>
      body != null && body!.adultOn(day) ? body!.restOn(day) : null;
  double? get used => rest == null ? null : rest! + moved;

  /// Positive is a deficit and negative a surplus. Null without a profile, or
  /// when no food was logged, because nothing eaten and nothing noted look alike.
  double? get deficit => used == null || meals == 0 ? null : used! - eaten;
  bool get complete => deficit != null && unknown == 0;
}

/// The average over days whose food is fully logged.
({double deficit, int days})? averageOf(Iterable<DayTotal> days) {
  final whole = days.where((day) => day.complete).toList();
  if (whole.isEmpty) return null;
  final sum = whole.fold(0.0, (sum, day) => sum + day.deficit!);
  return (deficit: sum / whole.length, days: whole.length);
}

/// Calories of one activity, or null without an adult's profile. The speed is
/// used when there is a distance, and otherwise how hard it felt.
double? activityKcal(
  Body? body,
  String day, {
  required String kind,
  required Duration moving,
  double? metres,
  int? level,
}) {
  if (body == null || !body.adultOn(day)) return null;
  if (metres != null && tracked.contains(kind)) {
    return burntMoving(kind, metres, moving, body.kg);
  }
  final met = levels[kind]?[level ?? 1];
  return met == null ? null : burnt(met, body.kg, moving);
}
