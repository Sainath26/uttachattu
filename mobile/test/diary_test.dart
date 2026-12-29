import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uttachathu/activity.dart';
import 'package:uttachathu/api.dart';
import 'package:uttachathu/body.dart';
import 'package:uttachathu/copy.dart';
import 'package:uttachathu/diary_look.dart';
import 'package:uttachathu/energy.dart';
import 'package:uttachathu/food.dart';
import 'package:uttachathu/home.dart';
import 'package:uttachathu/language.dart';
import 'package:uttachathu/look.dart';
import 'package:uttachathu/main.dart';
import 'package:uttachathu/month.dart';
import 'package:uttachathu/packs.dart';
import 'package:uttachathu/record.dart';
import 'package:uttachathu/route_map.dart';
import 'package:uttachathu/ruler.dart';
import 'package:uttachathu/store.dart';
import 'package:uttachathu/today.dart';
import 'package:uttachathu/tour.dart';
import 'package:uttachathu/words_diary.dart';
import 'package:uttachathu/you.dart';

import 'ask_test.dart' show FakeMic, Server;
import 'store_test.dart' show testStore;
import 'track_test.dart' show route;

/// A recorder that needs no phone.
class FakeRecorder extends Recorder {
  String state = 'none', text = '', allowed = 'precise';
  bool watched = false;
  DateTime now = DateTime(2026, 12, 29, 8);

  @override
  Future<String> location({required bool ask}) async {
    if (ask) allowed = 'precise';
    return allowed;
  }

  @override
  Future<void> allowNotice() async {}
  @override
  Future<void> watch(bool on) async => watched = on;
  @override
  Future<void> start(String kind, String title, String note) async {
    state = 'recording';
    text = 'h,${now.millisecondsSinceEpoch},$kind\n';
  }

  @override
  Future<void> pause() async {
    state = 'paused';
    text += 's,${now.millisecondsSinceEpoch}\n';
  }

  @override
  Future<void> resume() async {
    state = 'recording';
    text += 'r,${now.millisecondsSinceEpoch}\n';
  }

  @override
  Future<void> stop() async {
    if (state == 'recording') text += 's,${now.millisecondsSinceEpoch}\n';
    state = 'stopped';
  }

  @override
  Future<void> reopen(String title, String note) async => state = 'recording';
  @override
  Future<void> discard() async {
    state = 'none';
    text = '';
  }

  @override
  Future<RecorderReply> read(int from) async => (
    state: state,
    text: text.substring(from),
    now: now,
    accuracy: 6.0,
    here: null,
  );

  /// Moves on by some seconds at 3 m/s.
  void move(int seconds) {
    final start = now.millisecondsSinceEpoch;
    for (var i = 0; i <= seconds; i++) {
      text += 'p,${start + i * 1000},${i * 3 / 111194.93},77,100,5\n';
    }
    now = now.add(Duration(seconds: seconds));
  }
}

final today = dayOf(DateTime.now());

Body person({int age = 30, String? from}) => Body(
  male: true,
  born: DateTime.now().year - age,
  cm: 172,
  kg: 72,
  from: from ?? today,
);

Record packed({String energy = '40'}) => {
  ...Server().scan('en-IN'),
  'nutrients': [
    {
      'id': 'p1:9',
      'nutrientId': 'energy',
      'amount': energy,
      'unit': 'kcal',
      'basisKind': 'quantity',
      'basisQuantity': '100',
      'basisUnit': 'ml',
      'comparison': null,
    },
  ],
};

void main() {
  const host = MethodChannel('uttachathu/host');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late Store store;
  late FakeRecorder phone;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'toured': true,
      'overview': true,
      'agreed': 'n',
      'language': 'en-IN',
      'map': false,
    });
    store = testStore();
    Recorder.phone = phone = FakeRecorder();
    Recorder.running.value = false;
    messenger.setMockMethodCallHandler(
      host,
      (call) async => call.method == 'reminders' ? <Object>[] : null,
    );
  });
  tearDown(() => messenger.setMockMethodCallHandler(host, null));

  Future<void> open(WidgetTester tester, [Server? server]) async {
    await tester.pumpWidget(
      Uttachathu(
        store: store,
        api: ScanApi(client: MockClient((server ?? Server()).handle)),
        mic: FakeMic(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  test('every phrase of the diary is in every language', () {
    for (final MapEntry(:key, value: texts) in diaryWords.entries) {
      expect(texts, hasLength(languages.length), reason: key);
      expect(texts.every((text) => text.trim().isNotEmpty), isTrue);
      expect(words['en-IN'], isNot(contains(key)));
      // The blanks to fill in must survive translation.
      final blanks = RegExp(r'\{\w+\}');
      Set<String?> found(String text) =>
          blanks.allMatches(text).map((match) => match[0]).toSet();
      for (final text in texts) {
        expect(found(text), found(texts.first), reason: key);
      }
      expect(texts.skip(1), everyElement(isNot(texts.first)), reason: key);
    }
    expect(monthNames.values, everyElement(hasLength(12)));
    expect(dayNames.values, everyElement(hasLength(7)));
  });

  test('every phrase that a screen asks for exists', () {
    final asked = RegExp(r"\b(?:tr|say)\(\s*'(\w+)'");
    for (final file in Directory('lib').listSync().whereType<File>()) {
      for (final match in asked.allMatches(file.readAsStringSync())) {
        final key = match[1]!;
        expect(
          words['en-IN']!.containsKey(key) || diaryWords.containsKey(key),
          isTrue,
          reason: '${file.path}: $key',
        );
      }
    }
    for (final kind in levels.keys) {
      expect(diaryWords, contains('k_$kind'));
    }
  });

  test('numbers and first names of packs', () {
    expect(grouped(123456.4), '1,23,456');
    expect(grouped(1965), '1,965');
    expect(grouped(-12), '−12');
    expect(grouped(0), '0');
    expect(clock(const Duration(minutes: 31, seconds: 12)), '31:12');
    expect(clock(const Duration(hours: 1, minutes: 2)), '1:02:00');
    Record maker(String text) => {
      'localizedSections': [
        {'kind': 'maker', 'text': text},
      ],
    };
    expect(
      packName(maker('Mfd. & Marketed by: EXAMPLE FOODS, Chennai'), '-'),
      'EXAMPLE FOODS',
    );
    expect(packName(maker('Packed by\nSAMPLE MILLS'), '-'), 'SAMPLE MILLS');
    expect(
      packName(Server().scan('en-IN'), '-'),
      'Acidity regulator (INS 330)',
    );
    expect(packName({}, 'This pack'), 'This pack');
  });

  testWidgets('the first start ends with a choice, and both lead to Today', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'language': 'en-IN'});
    await open(tester);
    for (var page = 0; page < 6; page++) {
      await tap(tester, find.text('Next'));
    }
    expect(find.text('Your diary stays on this phone'), findsOne);
    await tap(tester, find.text('Not now, just scan labels'));
    expect(find.byType(Tour), findsNothing);
    expect(find.text('What’s in your packet?'), findsOne);
    final prefs = await SharedPreferences.getInstance();
    expect((prefs.getBool('toured'), prefs.getBool('overview')), (true, true));
  });

  testWidgets('someone who updates sees only what is new', (tester) async {
    SharedPreferences.setMockInitialValues({
      'language': 'en-IN',
      'toured': true,
    });
    await open(tester);
    await tap(tester, find.text('Set up my profile'));
    expect(find.byType(BodyPage), findsOne);
  });

  testWidgets('the language can be changed on the page after an update', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'language': 'te-IN',
      'toured': true,
    });
    await open(tester);
    await tap(tester, find.byType(LanguageButton));
    await tap(tester, find.text('English').last);
    expect(find.text('Set up my profile'), findsOne);
    await tap(tester, find.text('Not now, just scan labels'));
    expect(find.text('What’s in your packet?'), findsOne);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('language'), 'en-IN');
  });

  testWidgets('the language can be changed on every main screen', (
    tester,
  ) async {
    await open(tester);
    final names = ['தமிழ்', 'తెలుగు', 'हिन्दी', 'English'];
    final icons = [
      Icons.home_outlined,
      Icons.inventory_2_outlined,
      Icons.directions_run,
      Icons.calendar_month_outlined,
    ];
    for (var at = 0; at < 4; at++) {
      await tap(tester, find.byIcon(icons[at]).last);
      await tap(tester, find.byType(LanguageButton));
      await tap(tester, find.text(names[at]).last);
      expect(
        tester.widget<LanguageButton>(find.byType(LanguageButton)).locale,
        ['ta-IN', 'te-IN', 'hi-IN', 'en-IN'][at],
      );
    }
  });

  testWidgets('the scan icon opens the scanner from every main screen', (
    tester,
  ) async {
    await open(tester);
    for (final screen in [
      Icons.home_outlined,
      Icons.inventory_2_outlined,
      Icons.directions_run,
      Icons.calendar_month_outlined,
    ]) {
      await tap(tester, find.byIcon(screen).last);
      await tap(tester, find.byTooltip('Scan a pack'));
      expect(find.byType(Scanner), findsOne);
      await tap(tester, find.byTooltip('Close'));
      expect(find.byType(Scanner), findsNothing);
    }
  });

  testWidgets('a scan is saved by itself and opens without the server', (
    tester,
  ) async {
    final server = Server();
    await open(tester, server);
    await tap(tester, find.text('Scan a pack'));
    await tap(tester, find.text('Open synthetic example'));
    expect(find.text('The text is saved in Packs, on this phone.'), findsOne);
    await tap(tester, find.byTooltip('Close'));
    expect(find.text('Latest packs'), findsOne);
    server.status = 500; // the server's copy is of no use from here
    final asked = server.paths.length;
    await tap(tester, find.text('Packs'));
    await tap(tester, find.text('Acidity regulator (INS 330)').last);
    expect(find.byType(PackPage), findsOne);
    expect(find.text('37.25 g'), findsWidgets);
    expect(server.paths.length, asked);
    // The whole-pack table comes from what was saved.
    await tap(tester, find.textContaining('Whole pack ·'));
    expect(find.text('37.25 g'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the small panel saves its scan too', (tester) async {
    await tester.pumpWidget(
      Uttachathu(
        store: store,
        quick: true,
        api: ScanApi(client: MockClient(Server().handle)),
        mic: FakeMic(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Home), findsNothing);
    await tap(tester, find.text('Open synthetic example'));
    expect(await store.packs(), hasLength(1));
  });

  testWidgets('another language updates the same saved pack', (tester) async {
    await open(tester);
    await tap(tester, find.text('Scan a pack'));
    await tap(tester, find.text('Open synthetic example'));
    await tap(tester, find.byType(LanguageButton));
    await tap(tester, find.text('தமிழ்').last);
    expect((await store.packs()).single.locale, 'ta-IN');
    await tap(tester, find.text(wording('ta-IN', 'hadThis')));
    expect(find.byType(FoodPage), findsOne);
  });

  testWidgets('the profile gives the deficit after food is added', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.text('Set up my profile'));
    final save = find.widgetWithText(FilledButton, 'Save');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tap(tester, find.text('Male'));
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.byType(TextField).at(1), '172');
    await tester.enterText(find.byType(TextField).at(2), '72');
    await tester.pumpAndSettle();
    // 10 × 72 + 6.25 × 172 − 5 × 30 + 5
    expect(find.textContaining('about 1,650 kcal a day'), findsOne);
    await tap(tester, save);
    expect(find.text('Add what you eat to see your deficit.'), findsOne);

    await tap(tester, find.text('Add what you ate'));
    await tap(tester, find.text('Type it in'));
    await tester.enterText(find.byType(TextField).first, 'Masala dosa');
    await tester.enterText(find.byType(TextField).last, '350');
    await tester.pumpAndSettle();
    await tap(tester, find.textContaining('Add to this day'));
    expect(find.text('Deficit'), findsOne);
    expect(find.text('1,650 used − 350 eaten'), findsOne);
    expect(find.textContaining('1,300', findRichText: true), findsOne);

    await store.saveMeal(
      Meal(
        at: DateTime.now(),
        day: today,
        slot: 'dinner',
        name: 'A',
        kcal: 2000,
      ),
    );
    await store.saveMeal(
      Meal(at: DateTime.now(), day: today, slot: 'dinner', name: 'B'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Surplus'), findsOne);
    expect(find.text('Incomplete: some food has no calories.'), findsOne);
  });

  testWidgets('under 18 there is food but no deficit', (tester) async {
    await store.saveBody(person(age: 15));
    await open(tester);
    expect(find.textContaining('Under 18'), findsOne);
    expect(find.text('Deficit'), findsNothing);
  });

  testWidgets('food from a pack is worked out from its label', (tester) async {
    await store.keepScan(packed(), 'Mango milk');
    await open(tester);
    await tap(tester, find.text('Add what you ate'));
    await tap(tester, find.text('Saved pack'));
    await tap(tester, find.text('Mango milk'));
    expect(find.textContaining('100 kcal', findRichText: true), findsWidgets);
    await tap(tester, find.text('Half the pack'));
    await tap(tester, find.textContaining('Add to this day'));
    final meal = (await store.meals(today)).single;
    expect((meal.kcal, meal.amount, meal.unit), (50, 125, 'ml'));

    // It opens again with the same amount, and can be deleted.
    await tap(tester, find.text('50 kcal'));
    expect(find.text('Change this entry'), findsOne);
    await tap(tester, find.byTooltip('Delete'));
    expect(await store.meals(today), isEmpty);
  });

  testWidgets('a typed dish gets its calories, which can be changed', (
    tester,
  ) async {
    final server = Server();
    await open(tester, server);
    await tap(tester, find.text('Add what you ate'));
    await tester.enterText(find.byType(TextField).first, '2 dosa');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    // Nothing but the name of the dish is sent.
    expect(server.dishes.single, {'text': '2 dosa', 'noticeRevision': 'n'});
    expect(find.text('306'), findsOne);
    expect(find.textContaining('An estimate from Sarvam AI'), findsOne);
    tester.widget<Ruler>(find.byType(Ruler)).onChanged(5); // three of them
    await tester.pumpAndSettle();
    expect(find.text('459'), findsOne);
    await tap(tester, find.textContaining('Add to this day · 459 kcal'));
    var meal = (await store.meals(today)).single;
    expect((meal.kcal, meal.amount, meal.unit), (459, 3, 'piece'));
    expect(meal.guess, isTrue);
    expect(find.textContaining('3 × piece · estimate'), findsOne);

    // It opens again as an estimate. A number typed over it is the person's.
    await tap(tester, find.text('459 kcal'));
    expect(find.byType(Ruler), findsOne);
    await tester.enterText(find.text('459'), '400');
    await tester.pumpAndSettle();
    expect(find.textContaining('An estimate from Sarvam AI'), findsNothing);
    await tap(tester, find.textContaining('Save'));
    meal = (await store.meals(today)).single;
    expect((meal.kcal, meal.guess), (400, false));
    expect(server.dishes, hasLength(1));
  });

  testWidgets('another dish drops the old estimate', (tester) async {
    await open(tester);
    await tap(tester, find.text('Add what you ate'));
    await tester.enterText(find.byType(TextField).first, 'dosa');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Fill in the calories'));
    expect(find.text('306'), findsOne);
    await tester.enterText(find.byType(TextField).first, 'idli');
    await tester.pumpAndSettle();
    expect(find.text('306'), findsNothing);
    expect(find.byType(Ruler), findsNothing);
  });

  testWidgets('without an estimate the calories are typed', (tester) async {
    final server = Server()..dish = {'known': false};
    await open(tester, server);
    await tap(tester, find.text('Add what you ate'));
    await tester.enterText(find.byType(TextField).first, 'table');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Fill in the calories'));
    expect(find.textContaining('No estimate for this'), findsOne);
    for (final broken in [
      () => server.status = 503,
      () => server.dish = null, // a server from before this feature
    ]) {
      broken();
      await tap(tester, find.text('Fill in the calories'));
      expect(find.textContaining('Could not get an estimate'), findsOne);
    }
    await tester.enterText(find.byType(TextField).at(1), '250');
    await tap(tester, find.textContaining('Add to this day'));
    final meal = (await store.meals(today)).single;
    expect((meal.kcal, meal.unit, meal.guess), (250, null, false));
  });

  testWidgets('the first dish asks for the access code once', (tester) async {
    final server = Server()..code = 'right';
    await open(tester, server);
    await tap(tester, find.text('Add what you ate'));
    await tester.enterText(find.byType(TextField).first, 'dosa');
    await tester.pumpAndSettle();
    // The button keeps turning behind the question, so nothing ever settles.
    Future<void> wait() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await tester.tap(find.text('Fill in the calories'));
    await wait();
    for (final typed in ['wrong', 'right']) {
      expect(find.byType(AlertDialog), findsOne);
      await tester.enterText(find.byType(TextField).last, typed);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(FilledButton),
        ),
      );
      await wait();
    }
    expect(find.text('306'), findsOne);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('code'), 'right');
  });

  testWidgets('a label without energy never counts as nothing', (tester) async {
    await store.keepScan(Server().scan('en-IN'), 'Plain');
    await open(tester);
    await tap(tester, find.text('Add what you ate'));
    await tap(tester, find.text('Saved pack'));
    await tap(tester, find.text('Plain').last);
    expect(find.textContaining('No usable energy value'), findsOne);
    await tap(tester, find.textContaining('Add to this day'));
    expect((await store.meals(today)).single.kcal, isNull);
  });

  testWidgets('a pack is renamed, found and deleted', (tester) async {
    await store.keepScan(packed(), 'First');
    await open(tester);
    await tap(tester, find.text('Packs'));
    await tap(tester, find.text('First').last);
    await tap(tester, find.byTooltip('Rename'));
    await tester.enterText(find.byType(TextField).last, 'Badam milk');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.text('Badam milk'), findsWidgets);
    await tap(tester, find.text('Delete this pack'));
    await tap(tester, find.widgetWithText(FilledButton, 'Delete'));
    expect(find.byType(PackPage), findsNothing);
    expect(await store.packs(), isEmpty);
  });

  testWidgets('an activity by hand gets its calories from the profile', (
    tester,
  ) async {
    await store.saveBody(person());
    await open(tester);
    await tap(tester, find.text('Add an activity by hand'));
    await tap(tester, find.text('Save'));
    final one = (await store.activities()).single;
    // (5.0 − 1) × 72 kg × 0.5 h
    expect((one.kind, one.kcal, one.gps), ('gym', 144, false));
    expect(find.text('144 kcal'), findsOne);
  });

  testWidgets('a run is recorded, paused, finished and saved', (tester) async {
    await store.saveBody(person());
    await open(tester);
    await tap(tester, find.text('Activity').last);
    await tester.tap(find.text('Run'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(phone.watched, isTrue);
    expect(find.text('GPS ready, accurate to 6 m'), findsOne);
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(seconds: 1));
    phone.move(600);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('1.80 km'), findsOne);
    expect(find.text('10:00'), findsOne);

    await tester.tap(find.byTooltip('Lock the screen'));
    await tester.pump();
    await tester.tap(find.text('Pause'), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 1));
    expect(phone.state, 'recording');
    await tester.longPress(find.text('Press and hold to unlock'));
    await tester.pump();

    await tester.tap(find.text('Pause'));
    await tester.pump(const Duration(seconds: 1));
    expect(phone.state, 'paused');
    phone.now = phone.now.add(const Duration(minutes: 5));
    await tester.tap(find.text('Finish and save'));
    await tester.pumpAndSettle();
    expect(phone.state, 'none');
    final one = (await store.activities()).single;
    expect(one.moving, const Duration(minutes: 10));
    expect(one.metres, closeTo(1800, 6));
    expect(one.kcal, greaterThan(80));
    expect(find.byType(ActivityPage), findsOne);
    expect(find.text('Each kilometre'), findsOne);
    expect(find.byType(RouteMap), findsOne);
  });

  testWidgets('a recording that was cut short is offered again', (
    tester,
  ) async {
    phone
      ..state = 'stopped'
      ..text = route(kind: 'walk', speed: 1.5, seconds: 300);
    await open(tester);
    expect(find.text('An unfinished recording'), findsOne);
    await tap(tester, find.text('Save'));
    expect((await store.activities()).single.metres, closeTo(450, 6));
    expect(phone.text, isEmpty);
  });

  testWidgets('without permission the reason comes before the question', (
    tester,
  ) async {
    phone.allowed = 'denied';
    await open(tester);
    await tap(tester, find.text('Activity').last);
    await tester.tap(find.text('Walk'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Start'), findsNothing);
    await tester.tap(find.text('Allow location'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Start'), findsOne);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(phone.watched, isFalse);
  });

  testWidgets('the month shows each day and averages only full ones', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final last = DateTime(now.year, now.month - 1, 10);
    await store.saveBody(person(from: dayOf(last)));
    final rest = person().restOn(dayOf(last));
    for (final (day, kcal) in [(10, 1000.0), (11, null)]) {
      await store.saveMeal(
        Meal(
          at: last,
          day: dayOf(DateTime(last.year, last.month, day)),
          slot: 'lunch',
          name: 'x',
          kcal: kcal,
        ),
      );
    }
    await open(tester);
    await tap(tester, find.text('Month').last);
    await tap(tester, find.byTooltip('Earlier month'));
    expect(find.textContaining('Fully logged days: 1.'), findsOne);
    expect(find.text('−${grouped(rest - 1000)}'), findsOne);
    expect(find.text('?'), findsOne);
    await tap(tester, find.text('−${grouped(rest - 1000)}'));
    expect(find.byType(DayPage), findsOne);
  });

  testWidgets('a copy is saved, everything deleted, and the copy restored', (
    tester,
  ) async {
    await store.keepScan(packed(), 'Mango milk');
    Uint8List? file;
    messenger.setMockMethodCallHandler(host, (call) async {
      if (call.method == 'saveFile') {
        file = (call.arguments as Map)['bytes'] as Uint8List;
        return true;
      }
      if (call.method == 'openFile') return file;
      return call.method == 'reminders' ? <Object>[] : null;
    });
    await open(tester);
    await tap(tester, find.byTooltip('You'));
    await tap(tester, find.text('Save a copy'));
    await tap(tester, find.text('Save'));
    expect(file, isNotNull);
    await tap(tester, find.text('Delete the whole diary'));
    await tap(tester, find.widgetWithText(FilledButton, 'Delete'));
    expect(await store.packs(), isEmpty);
    await tap(tester, find.text('Restore a copy'));
    await tap(tester, find.text('Choose the file'));
    expect(await store.packs(), hasLength(1));
  });

  for (final locale in languages.keys) {
    for (final (width, scale) in [(320.0, 1.0), (360.0, 2.0)]) {
      testWidgets('every screen fits at $width px, ${scale}x, in $locale', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({'language': locale});
        tester.view
          ..physicalSize = Size(width, 700)
          ..devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await store.saveBody(person());
        final pack = await store.keepScan(packed(), 'Mango milk');
        await store.saveMeal(
          Meal(
            at: DateTime.now(),
            day: today,
            slot: 'breakfast',
            name: 'Idli',
            packId: pack,
            kcal: 90,
            amount: 100,
            unit: 'ml',
          ),
        );
        final id = await store.saveActivity(
          Activity(
            at: DateTime.now(),
            day: today,
            kind: 'run',
            moving: const Duration(minutes: 70),
            metres: 12500,
            climb: 40,
            kcal: 700,
            gps: true,
          ),
          route: route(seconds: 900),
        );
        final diary = Diary(store)..locale = locale;
        final saved = await store.pack(pack);
        phone.state = 'paused';
        phone.text = 'h,0,run\ns,4000000\n';
        for (final screen in <Widget>[
          Tour(
            locale: locale,
            onLanguage: (_) {},
            onFamily: () {},
            onQuick: () {},
            overview: true,
            onlyOverview: true,
          ),
          for (var page = 0; page < 7; page++)
            Tour(
              locale: locale,
              onLanguage: (_) {},
              onFamily: () {},
              onQuick: () {},
              overview: true,
              start: page,
            ),
          FoodPage(
            diary: diary,
            day: today,
            meal: Meal(
              at: DateTime.now(),
              day: today,
              slot: 'lunch',
              name: 'Dosa',
              kcal: 306,
              amount: 2,
              unit: 'piece',
              guess: true,
            ),
          ),
          BodyPage(diary: diary),
          DayPage(diary: diary, day: today),
          PacksPage(diary: diary, actions: const []),
          PackPage(diary: diary, id: pack),
          FoodPage(diary: diary, day: today),
          FoodPage(diary: diary, day: today, pack: saved),
          ActivitiesPage(diary: diary, actions: const []),
          HandPage(diary: diary, day: today),
          ActivityPage(diary: diary, id: id),
          RecordPage(diary: diary, kind: 'run'),
          MonthPage(diary: diary, actions: const []),
          YouPage(diary: diary, onLanguage: (_) async {}, onTour: () {}),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: appTheme,
              key: UniqueKey(),
              home: Scaffold(body: screen),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            tester.takeException(),
            isNull,
            reason: '${screen.runtimeType}',
          );
        }
        await tester.pumpWidget(const SizedBox());
        phone.state = 'none';
        await open(tester);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
