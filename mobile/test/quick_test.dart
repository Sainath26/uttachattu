import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show ClientException, Response;
import 'package:http/testing.dart';
import 'package:image/image.dart' as image;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uttachathu/api.dart';
import 'package:uttachathu/ask.dart';
import 'package:uttachathu/blur.dart';
import 'package:uttachathu/copy.dart';
import 'package:uttachathu/main.dart';
import 'package:uttachathu/profiles.dart';
import 'package:uttachathu/quick.dart';

import 'ask_test.dart' show FakeMic, Server;
import 'features_test.dart' show Pack;

/// A label that names nuts without the kind, and milk among the ingredients.
class Family extends Pack {
  Family({super.allergens});

  @override
  Record scan(String locale) => {
    ...super.scan(locale),
    'declarations': [
      {
        'id': 'p1:1',
        'qualifier': 'mayContain',
        'allergens': ['a_nut_unspecified'],
      },
    ],
    'ingredientItems': [
      {
        'id': 'i1',
        'text': 'Milk solids',
        'translation': null,
        'factId': 'p1:0',
        'explained': false,
        'allergens': ['a_milk'],
      },
    ],
  };
}

class Hard extends Pack {
  @override
  Record scan(String locale) => {
    ...super.scan(locale),
    'state': 'partial',
    'issues': [
      {'section': 'label', 'code': 'hard_to_read', 'retryAction': 'retake'},
    ],
  };
}

Future<void> openPanel(
  WidgetTester tester,
  Server server, {
  double scale = 1,
}) async {
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: Uttachathu(
        quick: true,
        api: ScanApi(client: MockClient(server.handle)),
        mic: FakeMic(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> scan(WidgetTester tester) async {
  final button = find.text('Open synthetic example');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  const host = MethodChannel('uttachathu/host');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late List<String> native;
  Object? started;

  void save(List<Person> people) => SharedPreferences.setMockInitialValues({
    'guided': true,
    'agreed': 'n',
    'language': 'en-IN',
    'people': jsonEncode([for (final person in people) person.saved]),
  });

  setUp(() {
    save([]);
    native = [];
    started = true;
    messenger.setMockMethodCallHandler(host, (call) async {
      native.add(call.method);
      return switch (call.method) {
        'powerButton' || 'addWidget' || 'addTile' => started,
        'reminders' => <Object>[],
        _ => null,
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(host, null));

  testWidgets('the panel leaves the screen behind visible', (tester) async {
    await openPanel(tester, Pack());
    final page = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(page.backgroundColor, Colors.transparent);
    final top = tester.getTopLeft(find.textContaining('Uttachathu'));
    expect(top.dy, greaterThan(60));
  });

  testWidgets('key facts first, then everything, then back', (tester) async {
    await openPanel(tester, Pack());
    await scan(tester);
    expect(find.text('37.25 g'), findsOneWidget);
    expect(find.text('May contain nuts'), findsOneWidget);
    expect(find.text('Nutrition'), findsNothing);
    expect(find.byType(AskBar), findsOneWidget);
    await tester.ensureVisible(find.text('See everything'));
    await tester.tap(find.text('See everything'));
    await tester.pumpAndSettle();
    expect(find.text('See everything'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('See everything'), findsOneWidget);
  });

  testWidgets('a label without an allergen statement says so', (tester) async {
    await openPanel(tester, Pack(allergens: false));
    await scan(tester);
    expect(find.text(wording('en-IN', 'unknown')), findsOneWidget);
  });

  testWidgets('without a pack size the printed amount keeps its basis', (
    tester,
  ) async {
    await openPanel(tester, Server()..packed = false);
    await scan(tester);
    expect(find.text('14.9 g'), findsOneWidget);
    expect(find.textContaining('100 ml'), findsWidgets);
  });

  testWidgets('the panel fits at 200% text', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await openPanel(tester, Pack(), scale: 2);
    await scan(tester);
    expect(tester.takeException(), isNull);
  });

  group('photos', () {
    Photo photo(double edge) => (jpeg: Uint8List(0), edge: edge, light: 120);

    test('the sharper of two photos is sent', () {
      expect(sharpest([photo(6), photo(2.5)]).edge, 2.5);
      expect(sharpest([photo(2), photo(4)]).edge, 2);
    });

    test('a photo without print never replaces one that has some', () {
      expect(sharpest([photo(6), photo(0)]).edge, 6);
      expect(sharpest([photo(0), photo(6)]).edge, 6);
    });

    test('light is measured', () {
      image.Image filled(int level) => image.fill(
        image.Image(width: 64, height: 64),
        color: image.ColorRgb8(level, level, level),
      );
      expect(lightIn(filled(12)), lessThan(darkLimit));
      expect(lightIn(filled(200)), greaterThan(dimLimit));
    });

    test('a lost connection sends the photo again with the same ID', () async {
      final bodies = <String>[];
      final api = ScanApi(
        client: MockClient((request) async {
          bodies.add(request.body);
          if (bodies.length == 1) throw ClientException('lost');
          return Response('{"scanId":"s"}', 202);
        }),
      );
      final reply = await api.upload(
        jpeg: Uint8List(0),
        locale: 'en-IN',
        notice: 'n',
      );
      expect(reply['scanId'], 's');
      String id(String body) =>
          RegExp('name="requestId"\\s+([\\w-]+)').firstMatch(body)!.group(1)!;
      expect(id(bodies[0]), id(bodies[1]));
    });
  });

  testWidgets('a photo that was hard to read says to check the pack', (
    tester,
  ) async {
    await openPanel(tester, Hard());
    await scan(tester);
    expect(find.text(wording('en-IN', 'hardPhoto')), findsOneWidget);
    expect(find.text(wording('en-IN', 'partial')), findsNothing);
  });

  group('family', () {
    test('nuts of an unnamed kind count both ways', () {
      expect(allergensSeen(['a_peanut'], {'a_nut_unspecified'}), [
        'a_nut_unspecified',
      ]);
      expect(allergensSeen(['a_nut_unspecified'], {'a_peanut'}), ['a_peanut']);
      expect(allergensSeen(['a_milk'], {'a_peanut'}), isEmpty);
      expect(allergensSeen(['a_peanut', 'a_tree_nut'], {'a_nut_unspecified'}), [
        'a_nut_unspecified',
      ]);
    });

    testWidgets('each person is checked on the phone', (tester) async {
      save(const [
        Person(id: '1', name: 'Asha', allergens: ['a_peanut', 'a_milk']),
        Person(id: '2', name: 'Ravi', allergens: ['a_fish']),
        Person(id: '3', name: 'Mani', conditions: ['diabetes']),
      ]);
      final server = Family();
      await openPanel(tester, server);
      await scan(tester);
      expect(find.text('Asha: the label mentions Nuts, Milk.'), findsOneWidget);
      expect(
        find.textContaining('Ravi: Fish not seen in the text'),
        findsOneWidget,
      );
      expect(find.textContaining('Mani'), findsNothing);
      expect(find.textContaining('safe'), findsNothing);
    });
  });

  testWidgets('ways to open the panel, with steps when one cannot start', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: QuickAccessSheet(locale: 'en-IN')),
      ),
    );
    await tester.tap(find.text('Set up').first);
    await tester.pumpAndSettle();
    expect(native, contains('powerButton'));
    started = false;
    final tile = find.text('Set up').last;
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text(wording('en-IN', 'quickTileHand')), findsOneWidget);
  });
}
