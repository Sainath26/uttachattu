import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'api.dart';
import 'energy.dart';

/// A scanned label kept as text. Photos are never stored.
class SavedPack {
  SavedPack(Map<String, Object?> row)
    : id = row['id']! as int,
      at = DateTime.fromMillisecondsSinceEpoch(row['at']! as int),
      locale = row['locale']! as String,
      name = row['name']! as String,
      result = jsonDecode(row['result']! as String) as Record;
  final int id;
  final DateTime at;
  final String locale;
  final String name;
  final Record result;
}

class Meal {
  const Meal({
    this.id,
    required this.at,
    required this.day,
    required this.slot,
    required this.name,
    this.kcal,
    this.amount,
    this.unit,
    this.packId,
    this.guess = false,
  });
  Meal.of(Map<String, Object?> row)
    : id = row['id']! as int,
      at = DateTime.fromMillisecondsSinceEpoch(row['at']! as int),
      day = row['day']! as String,
      slot = row['slot']! as String,
      name = row['name']! as String,
      kcal = (row['kcal'] as num?)?.toDouble(),
      amount = (row['amount'] as num?)?.toDouble(),
      unit = row['unit'] as String?,
      packId = row['scan_id'] as int?,
      guess = row['guess'] == 1;
  final int? id;
  final DateTime at;
  final String day;

  /// breakfast, lunch, snack or dinner
  final String slot;
  final String name;

  /// Null when it is not known. It is never stored as 0 instead.
  final double? kcal;
  final double? amount;
  final String? unit;
  final int? packId;

  /// The calories are an estimate by Sarvam AI that nobody has changed.
  final bool guess;

  Map<String, Object?> get row => {
    'id': id,
    'at': at.millisecondsSinceEpoch,
    'day': day,
    'slot': slot,
    'name': name,
    'kcal': kcal,
    'amount': amount,
    'unit': unit,
    'scan_id': packId,
    'guess': guess ? 1 : 0,
  };
}

class Activity {
  const Activity({
    this.id,
    required this.at,
    required this.day,
    required this.kind,
    this.name = '',
    required this.moving,
    this.metres,
    this.climb,
    this.kcal,
    this.level,
    required this.gps,
  });
  Activity.of(Map<String, Object?> row)
    : id = row['id']! as int,
      at = DateTime.fromMillisecondsSinceEpoch(row['at']! as int),
      day = row['day']! as String,
      kind = row['kind']! as String,
      name = row['name']! as String,
      moving = Duration(seconds: row['seconds']! as int),
      metres = (row['metres'] as num?)?.toDouble(),
      climb = (row['climb'] as num?)?.toDouble(),
      kcal = (row['kcal'] as num?)?.toDouble(),
      level = row['level'] as int?,
      gps = row['gps'] == 1;
  final int? id;
  final DateTime at;
  final String day;
  final String kind;

  /// Empty until the person gives it a name of its own.
  final String name;
  final Duration moving;
  final double? metres;
  final double? climb;

  /// Null without a weight to work it out from.
  final double? kcal;

  /// How hard it was, from 0 to 2, for what was added by hand.
  final int? level;
  final bool gps;

  Activity changed({String? name, String? kind, double? Function()? kcal}) =>
      Activity(
        id: id,
        at: at,
        day: day,
        kind: kind ?? this.kind,
        name: name ?? this.name,
        moving: moving,
        metres: metres,
        climb: climb,
        kcal: kcal == null ? this.kcal : kcal(),
        level: level,
        gps: gps,
      );

  Map<String, Object?> get row => {
    'id': id,
    'at': at.millisecondsSinceEpoch,
    'day': day,
    'kind': kind,
    'name': name,
    'seconds': moving.inSeconds,
    'metres': metres,
    'climb': climb,
    'kcal': kcal,
    'level': level,
    'gps': gps ? 1 : 0,
  };
}

/// What is kept of a scan: the label only. The access to the server's copy, the
/// questions and the photos stay out.
Record keptText(Record result) => {
  for (final key in const [
    'state',
    'locale',
    'facts',
    'declarations',
    'nutrients',
    'packs',
    'packTotals',
    'ingredientItems',
    'localizedSections',
    'issues',
    'conflicts',
  ])
    if (result[key] != null) key: result[key],
};

/// Everything personal, in one database on this phone. Nothing here is sent.
class Store extends ChangeNotifier {
  Store({this.factory, this.file});
  final DatabaseFactory? factory;

  /// Where the database is. Null means the app's own folder.
  final String? file;
  Future<Database>? _open;

  static const tables = ['scans', 'profiles', 'meals', 'activities', 'routes'];

  Future<Database> get db => _open ??= _start();

  Future<Database> _start() async {
    final engine = factory ?? databaseFactory;
    return engine.openDatabase(
      file ?? path.join(await engine.getDatabasesPath(), 'diary.db'),
      options: OpenDatabaseOptions(
        version: 2,
        // Each one in memory, as in tests, is a database of its own.
        singleInstance: file != inMemoryDatabasePath,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          for (final sql in _tables) {
            await db.execute(sql);
          }
        },
        onUpgrade: (db, _, _) => db.execute(
          'ALTER TABLE meals ADD COLUMN guess INTEGER NOT NULL DEFAULT 0',
        ),
      ),
    );
  }

  static const _tables = [
    '''CREATE TABLE scans (id INTEGER PRIMARY KEY, at INTEGER NOT NULL,
       locale TEXT NOT NULL, name TEXT NOT NULL, words TEXT NOT NULL,
       result TEXT NOT NULL)''',
    '''CREATE TABLE profiles (day TEXT PRIMARY KEY, male INTEGER NOT NULL,
       born INTEGER NOT NULL, cm INTEGER NOT NULL, kg REAL NOT NULL)''',
    '''CREATE TABLE meals (id INTEGER PRIMARY KEY, at INTEGER NOT NULL,
       day TEXT NOT NULL, slot TEXT NOT NULL, name TEXT NOT NULL, kcal REAL,
       amount REAL, unit TEXT, guess INTEGER NOT NULL DEFAULT 0,
       scan_id INTEGER REFERENCES scans(id) ON DELETE SET NULL)''',
    '''CREATE TABLE activities (id INTEGER PRIMARY KEY, at INTEGER NOT NULL,
       day TEXT NOT NULL, kind TEXT NOT NULL, name TEXT NOT NULL,
       seconds INTEGER NOT NULL, metres REAL, climb REAL, kcal REAL,
       level INTEGER, gps INTEGER NOT NULL)''',
    '''CREATE TABLE routes (activity_id INTEGER PRIMARY KEY
       REFERENCES activities(id) ON DELETE CASCADE, points BLOB NOT NULL)''',
    'CREATE INDEX meals_day ON meals(day)',
    'CREATE INDEX activities_day ON activities(day)',
    'CREATE INDEX meals_scan ON meals(scan_id)',
  ];

  /// Tells open screens to read again, also after the small panel saved a scan.
  void refresh() => notifyListeners();

  /// Keeps a scan, or updates it when another side of the pack was added.
  Future<int> keepScan(Record result, String name, {int? id}) async {
    final kept = keptText(result);
    final words = [
      for (final fact in (kept['facts'] as List? ?? []).cast<Record>())
        fact['original'],
      for (final part
          in (kept['localizedSections'] as List? ?? []).cast<Record>())
        part['text'],
    ].join('\n').toLowerCase();
    final base = await db;
    final row = {
      'locale': kept['locale'] ?? 'en-IN',
      'words': words,
      'result': jsonEncode(kept),
    };
    var saved = id;
    if (id != null) {
      final changed = await base.update(
        'scans',
        row,
        where: 'id = ?',
        whereArgs: [id],
      );
      if (changed == 0) return id; // deleted meanwhile, and it stays deleted
    } else {
      saved = await base.insert('scans', {
        ...row,
        'at': DateTime.now().millisecondsSinceEpoch,
        'name': name,
      });
    }
    notifyListeners();
    return saved!;
  }

  Future<List<SavedPack>> packs({String search = '', int? limit}) async {
    final asked = search.trim().toLowerCase();
    // LIKE knows only the capitals of English, so both sides are lowered first.
    final like =
        '%${asked.replaceAllMapped(RegExp(r'[%_\\]'), (m) => '\\${m[0]}')}%';
    final rows = await (await db).query(
      'scans',
      where: asked.isEmpty
          ? null
          : r"lower(name) LIKE ? ESCAPE '\' OR words LIKE ? ESCAPE '\'",
      whereArgs: asked.isEmpty ? null : [like, like],
      orderBy: 'at DESC, id DESC',
      limit: limit,
    );
    return rows.map(SavedPack.new).toList();
  }

  Future<SavedPack?> pack(int id) async {
    final rows = await (await db).query(
      'scans',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.map(SavedPack.new).firstOrNull;
  }

  Future<void> renamePack(int id, String name) async {
    await (await db).update(
      'scans',
      {'name': name},
      where: 'id = ?',
      whereArgs: [id],
    );
    notifyListeners();
  }

  /// Meals from it keep their name and calories.
  Future<void> deletePack(int id) => _delete('scans', id);
  Future<void> deleteMeal(int id) => _delete('meals', id);
  Future<void> deleteActivity(int id) => _delete('activities', id);

  Future<void> _delete(String table, int id) async {
    await (await db).delete(table, where: 'id = ?', whereArgs: [id]);
    notifyListeners();
  }

  Future<void> deleteAllPacks() async {
    await (await db).delete('scans');
    notifyListeners();
  }

  /// Every profile, the oldest first.
  Future<List<Body>> bodies() async => [
    for (final row in await (await db).query('profiles', orderBy: 'day'))
      Body(
        from: row['day']! as String,
        male: row['male'] == 1,
        born: row['born']! as int,
        cm: row['cm']! as int,
        kg: (row['kg']! as num).toDouble(),
      ),
  ];

  /// The profile that counted on a day. Days before the first use the first.
  static Body? bodyOn(List<Body> all, String day) =>
      all.where((body) => body.from.compareTo(day) <= 0).lastOrNull ??
      all.firstOrNull;

  Future<Body?> body([String? day]) async =>
      bodyOn(await bodies(), day ?? dayOf(DateTime.now()));

  Future<void> saveBody(Body body) async {
    await (await db).insert('profiles', {
      'day': body.from,
      'male': body.male ? 1 : 0,
      'born': body.born,
      'cm': body.cm,
      'kg': body.kg,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await _fillCalories();
    notifyListeners();
  }

  /// Activities from before there was a profile get their calories now. Those
  /// that have them keep them.
  Future<void> _fillCalories() async {
    final base = await db;
    final all = await bodies();
    for (final row in await base.query('activities', where: 'kcal IS NULL')) {
      final activity = Activity.of(row);
      final kcal = activityKcal(
        bodyOn(all, activity.day),
        activity.day,
        kind: activity.kind,
        moving: activity.moving,
        metres: activity.metres,
        level: activity.level,
      );
      if (kcal == null) continue;
      await base.update(
        'activities',
        {'kcal': kcal},
        where: 'id = ?',
        whereArgs: [activity.id],
      );
    }
  }

  Future<void> saveMeal(Meal meal) async {
    await (await db).insert(
      'meals',
      meal.row,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    notifyListeners();
  }

  Future<List<Meal>> meals(String day) async => [
    for (final row in await (await db).query(
      'meals',
      where: 'day = ?',
      whereArgs: [day],
      orderBy: 'at, id',
    ))
      Meal.of(row),
  ];

  Future<int> saveActivity(Activity activity, {String? route}) async {
    final base = await db;
    final id = await base.transaction((txn) async {
      if (activity.id case final int known) {
        await txn.update(
          'activities',
          activity.row,
          where: 'id = ?',
          whereArgs: [known],
        );
        return known;
      }
      final id = await txn.insert('activities', activity.row);
      if (route != null) {
        await txn.insert('routes', {
          'activity_id': id,
          'points': Uint8List.fromList(gzip.encode(utf8.encode(route))),
        });
      }
      return id;
    });
    notifyListeners();
    return id;
  }

  /// From one day to another, both included, the newest first.
  Future<List<Activity>> activities({
    String from = '0000',
    String to = '9999',
  }) async => [
    for (final row in await (await db).query(
      'activities',
      where: 'day BETWEEN ? AND ?',
      whereArgs: [from, to],
      orderBy: 'at DESC, id DESC',
    ))
      Activity.of(row),
  ];

  Future<Activity?> activity(int id) async => (await (await db).query(
    'activities',
    where: 'id = ?',
    whereArgs: [id],
  )).map(Activity.of).firstOrNull;

  Future<String?> route(int activity) async {
    final rows = await (await db).query(
      'routes',
      where: 'activity_id = ?',
      whereArgs: [activity],
    );
    if (rows.isEmpty) return null;
    return utf8.decode(gzip.decode(rows.first['points']! as List<int>));
  }

  /// Totals for each day from one to another, both included.
  Future<List<DayTotal>> totals(String from, String to) async {
    final base = await db;
    final all = await bodies();
    Future<Map<String, Map<String, Object?>>> sums(String sql) async => {
      for (final row in await base.rawQuery(sql, [from, to]))
        row['day']! as String: row,
    };
    final food = await sums(
      'SELECT day, COUNT(*) AS n, SUM(kcal) AS kcal, SUM(kcal IS NULL) AS gaps '
      'FROM meals WHERE day BETWEEN ? AND ? GROUP BY day',
    );
    final moves = await sums(
      'SELECT day, COUNT(*) AS n, SUM(kcal) AS kcal '
      'FROM activities WHERE day BETWEEN ? AND ? GROUP BY day',
    );
    final end = dateOf(to);
    return [
      for (
        var date = dateOf(from);
        !date.isAfter(end);
        date = DateTime(date.year, date.month, date.day + 1)
      )
        if (dayOf(date) case final day)
          DayTotal(
            day: day,
            body: bodyOn(all, day),
            eaten: (food[day]?['kcal'] as num? ?? 0).toDouble(),
            meals: food[day]?['n'] as int? ?? 0,
            unknown: food[day]?['gaps'] as int? ?? 0,
            moved: (moves[day]?['kcal'] as num? ?? 0).toDouble(),
            activities: moves[day]?['n'] as int? ?? 0,
          ),
    ];
  }

  Future<DayTotal> total(String day) async => (await totals(day, day)).single;

  Future<void> deleteEverything() async {
    await (await db).transaction((txn) async {
      for (final table in tables.reversed) {
        await txn.delete(table);
      }
    });
    notifyListeners();
  }

  /// Everything in one file, readable without the app.
  Future<Uint8List> copy() async {
    final base = await db;
    return Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'app': 'uttachathu',
          'version': 2,
          for (final table in tables)
            table: [
              for (final row in await base.query(table))
                {
                  for (final MapEntry(:key, :value) in row.entries)
                    key: value is Uint8List ? base64Encode(value) : value,
                },
            ],
        }),
      ),
    );
  }

  /// Replaces everything with a copy. A file that does not fit changes nothing.
  Future<void> restore(Uint8List bytes) async {
    final Record data;
    try {
      data = jsonDecode(utf8.decode(bytes)) as Record;
    } catch (_) {
      throw const FormatException('not a copy');
    }
    if (data['app'] != 'uttachathu' || ![1, 2].contains(data['version'])) {
      throw const FormatException('not a copy');
    }
    try {
      await (await db).transaction((txn) async {
        for (final table in tables.reversed) {
          await txn.delete(table);
        }
        for (final table in tables) {
          for (final row in (data[table] as List).cast<Record>()) {
            await txn.insert(table, {
              ...row,
              if (table == 'routes')
                'points': base64Decode(row['points'] as String),
            });
            if (table == 'scans') SavedPack({...row}); // must be readable
          }
        }
      });
    } catch (_) {
      throw const FormatException('not a copy');
    }
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_open?.then((db) => db.close()));
    super.dispose();
  }
}
