import 'package:flutter_test/flutter_test.dart';
import 'package:uttachathu/energy.dart';

Body body({bool male = true, int born = 1996, int cm = 172, double kg = 72}) =>
    Body(male: male, born: born, cm: cm, kg: kg, from: '2026-01-01');

void main() {
  test('resting calories follow the published formula', () {
    // 720 + 1075 - 150 + 5, and the same with -161
    expect(body().restOn('2026-12-29'), 1650);
    expect(body(male: false).restOn('2026-12-29'), 1484);
  });

  test('a speed is read between two printed ones', () {
    expect(metAt('run', 6.15 * 1.609344), closeTo(9.3, 1e-9));
    expect(metAt('walk', 3.4 * 1.609344), closeTo(4.3, 1e-9)); // halfway
    expect(metAt('ride', 200), 16.8);
    expect(metAt('walk', 0), 2.3);
  });

  test('an activity leaves out resting, which the day already counts', () {
    // (9.3 - 1) x 72 kg x 0.5 h
    expect(
      burntMoving('run', 6.15 * 1609.344 / 2, const Duration(minutes: 30), 72),
      closeTo(298.8, .01),
    );
    expect(burntMoving('run', 100, Duration.zero, 72), 0);
  });

  group('energy from a label', () {
    Map<String, dynamic> label(
      List<List<Object?>> energies, {
      String size = '250',
      String unit = 'ml',
    }) => {
      'packs': [
        {'quantity': size, 'unit': unit},
      ],
      'nutrients': [
        for (final [amount, of, kind, per, perUnit] in energies)
          {
            'nutrientId': 'energy',
            'amount': amount,
            'unit': of,
            'basisKind': kind,
            'basisQuantity': per,
            'basisUnit': perUnit,
          },
      ],
    };

    test('per 100 is preferred, and knows the pack', () {
      final found = PackEnergy.of(
        label([
          ['80', 'kcal', 'serve', '200', 'ml'],
          ['40', 'kcal', 'quantity', '100', 'ml'],
        ]),
      )!;
      expect(found.forAmount(250), 100);
      expect(found.size, 250);
    });

    test('kilojoules are converted', () {
      final found = PackEnergy.of(
        label([
          ['418.4', 'kJ', 'quantity', '100', 'g'],
        ]),
      )!;
      expect(found.forAmount(50), closeTo(50, 1e-9));
      expect(found.size, isNull); // the pack is in ml
    });

    test('a serving without a size counts in servings', () {
      final found = PackEnergy.of(
        label([
          ['47', 'kcal', 'serve', null, null],
        ]),
      )!;
      expect((found.unit, found.forAmount(3)), ('serving', 141));
    });

    test('no energy is unknown, not zero', () {
      expect(PackEnergy.of(label([])), isNull);
      expect(PackEnergy.of(null), isNull);
    });
  });

  group('a day', () {
    DayTotal day({
      Body? who,
      double eaten = 0,
      int meals = 1,
      int unknown = 0,
      double moved = 0,
    }) => DayTotal(
      day: '2026-12-29',
      body: who,
      eaten: eaten,
      meals: meals,
      unknown: unknown,
      moved: moved,
    );

    test('is resting and activity less food', () {
      final total = day(who: body(), eaten: 1150, moved: 330);
      expect((total.used, total.deficit), (1980, 830));
      expect(day(who: body(), eaten: 2000).deficit, -350);
    });

    test('has no result without a profile, without food or below 18', () {
      expect(day(eaten: 500).deficit, isNull);
      expect(day(who: body(), meals: 0).deficit, isNull);
      expect(day(who: body(born: 2010), eaten: 500).deficit, isNull);
    });

    test('only complete days are averaged', () {
      final average = averageOf([
        day(who: body(), eaten: 1450), // 200
        day(who: body(), eaten: 1750), // -100
        day(who: body(), eaten: 100, unknown: 1),
        day(who: body(), meals: 0),
      ])!;
      expect((average.deficit, average.days), (50, 2));
      expect(averageOf([day()]), isNull);
    });
  });

  test('days are plain local dates', () {
    expect(dayOf(DateTime(2026, 3, 9, 23, 59)), '2026-03-09');
  });
}
