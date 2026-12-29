import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uttachathu/energy.dart';
import 'package:uttachathu/store.dart';

import 'ask_test.dart' show Server;

Store testStore() =>
    Store(factory: databaseFactoryFfiNoIsolate, file: inMemoryDatabasePath);

void main() {
  late Store store;
  setUp(() => store = testStore());
  tearDown(() => store.dispose());

  final scan = {
    ...Server().scan('en-IN'),
    'accessToken': 'secret-token',
    'scanId': 'server-id',
    'expiresAt': 'soon',
  };
  Meal meal({String day = '2026-12-29', double? kcal = 100, int? pack}) => Meal(
    at: DateTime(2026, 12, 29, 9),
    day: day,
    slot: 'lunch',
    name: 'Mango milk',
    kcal: kcal,
    packId: pack,
  );

  test('a scan keeps the label and none of the access to the server', () async {
    final id = await store.keepScan(scan, 'Mango milk');
    final row = (await (await store.db).query('scans')).single;
    final text = jsonEncode(row);
    for (final secret in ['secret-token', 'server-id', 'suggestions']) {
      expect(text, isNot(contains(secret)));
    }
    final saved = (await store.pack(id))!;
    expect(saved.result['localizedSections'], scan['localizedSections']);
    expect(saved.name, 'Mango milk');
  });

  test('another side updates the scan, and a deleted one stays away', () async {
    final id = await store.keepScan(scan, 'One');
    await store.renamePack(id, 'Mine');
    await store.keepScan({...scan, 'state': 'partial'}, 'Two', id: id);
    final all = await store.packs();
    expect((all.single.name, all.single.result['state']), ('Mine', 'partial'));
    await store.deletePack(id);
    await store.keepScan(scan, 'Three', id: id);
    expect(await store.packs(), isEmpty);
  });

  test('a diary from before dish estimates keeps its meals', () async {
    final folder = await Directory.systemTemp.createTemp('diary');
    final file = '${folder.path}/diary.db';
    final old = await databaseFactoryFfiNoIsolate.openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE scans (id INTEGER PRIMARY KEY)');
          await db.execute('''CREATE TABLE meals (id INTEGER PRIMARY KEY,
            at INTEGER NOT NULL, day TEXT NOT NULL, slot TEXT NOT NULL,
            name TEXT NOT NULL, kcal REAL, amount REAL, unit TEXT,
            scan_id INTEGER REFERENCES scans(id) ON DELETE SET NULL)''');
        },
      ),
    );
    await old.insert('meals', meal().row..remove('guess'));
    await old.close();
    final now = Store(factory: databaseFactoryFfiNoIsolate, file: file);
    final kept = (await now.meals('2026-12-29')).single;
    expect((kept.name, kept.kcal, kept.guess), ('Mango milk', 100, false));
    await (await now.db).close();
    await folder.delete(recursive: true);
  });

  test('packs are found by name or by what the label says', () async {
    await store.keepScan(scan, 'Mango 100% milk');
    expect(await store.packs(search: 'MANGO'), hasLength(1));
    expect(await store.packs(search: 'acidity'), hasLength(1));
    expect(await store.packs(search: '100%'), hasLength(1));
    expect(await store.packs(search: '1_0'), isEmpty);
    expect(await store.packs(search: 'biscuit'), isEmpty);
  });

  test('a copy from before dish estimates can still be restored', () async {
    await store.saveMeal(meal());
    final copy = jsonDecode(utf8.decode(await store.copy())) as Map;
    copy['version'] = 1;
    ((copy['meals'] as List).single as Map).remove('guess');
    await store.restore(utf8.encode(jsonEncode(copy)));
    expect((await store.meals('2026-12-29')).single.guess, isFalse);
  });

  test('deleting a pack keeps what was eaten from it', () async {
    final id = await store.keepScan(scan, 'Mango milk');
    await store.saveMeal(meal(pack: id));
    await store.deletePack(id);
    final kept = (await store.meals('2026-12-29')).single;
    expect((kept.kcal, kept.packId), (100, null));
  });

  test('a new weight does not change past days', () async {
    Body body(double kg, String from) =>
        Body(male: true, born: 1996, cm: 172, kg: kg, from: from);
    await store.saveBody(body(72, '2026-12-10'));
    await store.saveBody(body(70, '2026-12-20'));
    for (final day in ['2026-12-05', '2026-12-19', '2026-12-20']) {
      await store.saveMeal(meal(day: day));
    }
    final days = await store.totals('2026-12-05', '2026-12-20');
    expect(days, hasLength(16));
    expect(days.first.deficit, 1550); // before the first profile
    expect(days[14].deficit, 1550);
    expect(days.last.deficit, 1530);
    expect(days[1].deficit, isNull);
  });

  test('a meal without calories makes the day incomplete', () async {
    await store.saveMeal(meal());
    await store.saveMeal(meal(kcal: null));
    final day = await store.total('2026-12-29');
    expect((day.meals, day.unknown, day.eaten), (2, 1, 100));
  });

  test('an activity counts, and its route goes with it', () async {
    final id = await store.saveActivity(
      Activity(
        at: DateTime(2026, 12, 29, 7),
        day: '2026-12-29',
        kind: 'run',
        moving: const Duration(minutes: 30),
        metres: 5000,
        kcal: 300,
        gps: true,
      ),
      route: 'line one\nline two',
    );
    expect(await store.route(id), 'line one\nline two');
    expect((await store.total('2026-12-29')).moved, 300);
    await store.deleteActivity(id);
    expect(await store.route(id), isNull);
  });

  test(
    'a copy brings everything back, and a wrong file changes nothing',
    () async {
      final pack = await store.keepScan(scan, 'Mango milk');
      await store.saveMeal(meal(pack: pack));
      await store.saveActivity(
        Activity(
          at: DateTime(2026, 12, 29, 7),
          day: '2026-12-29',
          kind: 'walk',
          moving: const Duration(minutes: 10),
          gps: true,
        ),
        route: 'here',
      );
      final copy = await store.copy();
      await store.deleteEverything();
      expect(await store.packs(), isEmpty);
      await store.restore(copy);
      expect((await store.meals('2026-12-29')).single.packId, pack);
      final walk = (await store.activities()).single;
      expect(await store.route(walk.id!), 'here');

      Uint8List file(Object data) => utf8.encode(jsonEncode(data));
      final half = jsonDecode(utf8.decode(copy)) as Map<String, dynamic>;
      half['meals'] = [
        {'id': 1, 'nonsense': true},
      ];
      for (final wrong in [
        utf8.encode('hello'),
        file({'app': 'other'}),
        file(half),
      ]) {
        await expectLater(store.restore(wrong), throwsFormatException);
      }
      expect(await store.packs(), hasLength(1));
    },
  );
}
