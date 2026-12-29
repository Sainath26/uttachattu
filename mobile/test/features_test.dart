import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as image;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uttachathu/api.dart';
import 'package:uttachathu/blur.dart';
import 'package:uttachathu/copy.dart';
import 'package:uttachathu/main.dart';
import 'package:uttachathu/portion.dart';
import 'package:uttachathu/reminders.dart';
import 'package:uttachathu/ruler.dart';
import 'package:uttachathu/voice.dart';

import 'ask_test.dart' show FakeMic, Server, openScan;

/// The pretend backend, with a date, an allergen statement and full amounts.
class Pack extends Server {
  Pack({this.days = 60, this.allergens = true, this.english = false});
  final int days;
  final bool allergens;
  final bool english;

  String get until => DateTime.now()
      .add(Duration(days: days))
      .toIso8601String()
      .substring(0, 10);

  @override
  Future<http.Response> handle(http.Request request) async {
    if (request.url.path.endsWith('/speech')) {
      spoken.add((jsonDecode(request.body) as Record)['sectionId']);
      return http.Response.bytes([1, 2, 3], 200);
    }
    return super.handle(request);
  }

  final List<Object?> spoken = [];

  @override
  Record scan(String locale) {
    final base = super.scan(locale);
    Record section(String id, String kind, String text) => {
      'id': id,
      'kind': kind,
      'text': text,
      'original': text,
      'untranslated': <Object>[],
      'playback': !(english && kind == 'declaration'),
    };
    return {
      ...base,
      'packTotals': [
        for (final (id, nutrient, amount, unit, comparison) in [
          ('p1:4', 'totalSugars', '37.25', 'g', null),
          ('p1:7', 'energy', '157.5', 'kcal', null),
          ('p1:8', 'energy', '659', 'kJ', null),
          ('p1:9', 'sodium', '1', 'mg', 'lessThan'),
        ])
          {
            'id': id,
            'nutrientId': nutrient,
            'amount': amount,
            'displayAmount': '${comparison == null ? '' : '<'}$amount',
            'comparison': comparison,
            'unit': unit,
            'quantity': '250',
            'quantityUnit': 'ml',
          },
      ],
      'localizedSections': [
        if (allergens) section('p1:1', 'declaration', 'May contain nuts'),
        section('date', 'date', 'Best before: soon.')..['until'] = until,
        section('diet_missing', 'diet', 'No mark seen'),
        section('p1:0', 'ingredients', 'Water, Sugar'),
      ],
    };
  }
}

/// Stands in for the audio player. Each clip ends when the test says so.
class FakeVoice implements Voice {
  int played = 0;
  Completer<void>? clip;

  void finish() {
    if (clip?.isCompleted == false) clip!.complete();
  }

  @override
  Future<void> play(Uint8List mp3, {required void Function() onStart}) {
    played++;
    onStart();
    return (clip = Completer<void>()).future;
  }

  @override
  Future<void> stop() async => finish();
  @override
  void dispose() {}
}

Future<FakeVoice> openAloud(WidgetTester tester, Server server) async {
  final voice = FakeVoice();
  await tester.pumpWidget(
    Uttachathu(
      api: ScanApi(client: MockClient(server.handle)),
      mic: FakeMic(),
      voice: voice,
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open synthetic example'));
  await tester.pumpAndSettle();
  return voice;
}

void main() {
  const host = MethodChannel('uttachathu/host');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late List<MethodCall> native;
  late bool notifications;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'toured': true,
      'agreed': 'n',
      'language': 'en-IN',
    });
    native = [];
    notifications = true;
    messenger.setMockMethodCallHandler(host, (call) async {
      native.add(call);
      return switch (call.method) {
        'allowNotifications' => notifications,
        'reminders' => [
          for (final call in native)
            if (call.method == 'addReminder') call.arguments,
        ],
        _ => null,
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(host, null));

  Future<void> tapOn(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  group('portion', () {
    test('amounts are rounded as the backend rounds them', () {
      expect(shownAmount(18.625), '18.63');
      expect(shownAmount(37.25), '37.25');
      expect(shownAmount(100), '100');
      expect(shownAmount(12.5), '12.5');
      expect(shownAmount(0), '0');
      expect(shownAmount(.001), '<0.01');
      expect(shownAmount(.101, 'lessThan'), '<0.11');
      expect(shownAmount(.1, 'atMost'), '≤0.1');
    });

    testWidgets('half, a quarter and pieces change the sugar', (tester) async {
      await openScan(tester, Pack(), FakeMic());
      expect(find.text('125'), findsOneWidget);
      expect(find.text('/ 250 ml'), findsOneWidget);
      expect(find.text('18.63 g'), findsOneWidget);
      expect(find.text('78.75 kcal'), findsOneWidget);
      expect(find.text('<0.5 mg'), findsOneWidget);
      expect(find.textContaining('kJ'), findsNothing);

      await tapOn(tester, find.text('A quarter of the pack'));
      expect(find.text('9.31 g'), findsOneWidget);

      await tapOn(tester, find.text('Count in pieces'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Pieces in the pack'),
        '10',
      );
      await tester.pumpAndSettle();
      tester.widget<Ruler>(find.byType(Ruler)).onChanged(3);
      await tester.pumpAndSettle();
      expect(find.text('/ 10 · 75 ml'), findsOneWidget);
      expect(find.text('11.18 g'), findsOneWidget);
    });

    testWidgets('no pack size means no slider', (tester) async {
      await openScan(tester, Server()..packed = false, FakeMic());
      expect(find.byType(PortionPanel), findsNothing);
    });
  });

  group('read everything', () {
    testWidgets('reads each part in turn, then stops', (tester) async {
      final server = Pack()..speech = true;
      final player = await openAloud(tester, server);
      await tapOn(tester, find.text('Read everything aloud'));
      expect(player.played, 1);
      expect(find.text('Stop'), findsOneWidget);
      for (var part = 2; part <= 4; part++) {
        player.finish();
        await tester.pumpAndSettle();
        expect(player.played, part);
      }
      player.finish();
      await tester.pumpAndSettle();
      expect(player.played, 4);
      expect(server.spoken, ['p1:1', 'nutrition', 'date', 'p1:0']);
      expect(find.text('Read everything aloud'), findsOneWidget);
      expect(find.textContaining('could not be read aloud'), findsNothing);
    });

    testWidgets('stopping ends it', (tester) async {
      final player = await openAloud(tester, Pack()..speech = true);
      await tapOn(tester, find.text('Read everything aloud'));
      await tapOn(tester, find.text('Stop'));
      expect(find.text('Read everything aloud'), findsOneWidget);
      expect(player.played, 1);
    });

    testWidgets('an allergen line that cannot be spoken is pointed out', (
      tester,
    ) async {
      final player = await openAloud(
        tester,
        Pack(english: true)..speech = true,
      );
      await tapOn(tester, find.text('Read everything aloud'));
      for (var part = 0; part < 3; part++) {
        player.finish();
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('could not be read aloud'), findsOneWidget);
    });
  });

  group('starting server', () {
    testWidgets('a slow server is waited for, not reported as broken', (
      tester,
    ) async {
      final server = Server();
      var calls = 0;
      await tester.pumpWidget(
        Uttachathu(
          api: ScanApi(
            client: MockClient((request) async {
              calls++;
              if (calls == 1) return Completer<http.Response>().future;
              if (calls == 2) return http.Response('<html>502</html>', 502);
              return server.handle(request);
            }),
          ),
          mic: FakeMic(),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Starting up'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      expect(find.textContaining('Starting up'), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(calls, 3);
      expect(find.textContaining('Starting up'), findsNothing);
      expect(find.text('Open synthetic example'), findsOneWidget);
    });

    testWidgets('no connection is still reported at once', (tester) async {
      await tester.pumpWidget(
        Uttachathu(
          api: ScanApi(
            client: MockClient((_) async => throw http.ClientException('off')),
          ),
          mic: FakeMic(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Cannot reach the server'), findsOneWidget);
    });

    testWidgets('after a long break the server is woken before a photo goes', (
      tester,
    ) async {
      final server = Server();
      final api = ScanApi(client: MockClient(server.handle));
      await tester.pumpWidget(Uttachathu(api: api, mic: FakeMic()));
      await tester.pumpAndSettle();
      api.lastReply = DateTime.now().subtract(const Duration(minutes: 20));
      server.paths.clear();
      await tapOn(tester, find.text('Open synthetic example'));
      expect(server.paths.take(2), ['GET /v1/capabilities', 'POST /v1/scans']);
    });
  });

  group('blur', () {
    image.Image print() {
      final page = image.Image(width: 700, height: 700);
      image.fill(page, color: image.ColorRgb8(250, 250, 250));
      for (var y = 20; y < 660; y += 34) {
        image.drawString(
          page,
          'Ingredients: water, sugar, INS 330 (21.9 mg)',
          font: image.arial24,
          x: 20,
          y: y,
          color: image.ColorRgb8(20, 20, 20),
        );
      }
      return page;
    }

    test('sharp print passes and unreadable print does not', () {
      expect(edgeWidth(print()), lessThan(3));
      expect(isBlurry(image.gaussianBlur(print(), radius: 1)), isFalse);
      expect(isBlurry(image.gaussianBlur(print(), radius: 9)), isTrue);
    });

    test('a photo shaken sideways is caught', () {
      final page = print(), shaken = image.Image.from(page);
      for (final pixel in shaken) {
        var sum = 0.0;
        for (var i = 0; i < 24; i++) {
          sum += page.getPixel((pixel.x - i).clamp(0, 699), pixel.y).r;
        }
        pixel.setRgb(sum / 24, sum / 24, sum / 24);
      }
      expect(edgeWidth(shaken), greaterThan(edgeWidth(page) * 2));
    });

    test('a plain picture is not judged', () {
      expect(isBlurry(image.Image(width: 400, height: 400)), isFalse);
      expect(isBlurry(image.Image(width: 8, height: 8)), isFalse);
    });
  });

  group('reminder', () {
    test('only times still ahead are offered', () {
      final now = DateTime(2027, 1, 10, 12);
      expect(Reminders.open(DateTime(2027, 1, 30), now), [1, 3, 7]);
      expect(Reminders.open(DateTime(2027, 1, 13), now), [1]);
      expect(Reminders.open(DateTime(2027, 1, 11), now), isEmpty);
      expect(Reminders.open(DateTime(2026, 1, 1), now), isEmpty);
      expect(Reminders.time(DateTime(2027, 3, 1), 3), DateTime(2027, 2, 26, 9));
    });

    testWidgets('is set on the phone, and nothing is sent', (tester) async {
      final server = Pack();
      await openScan(tester, server, FakeMic());
      final sent = server.paths.length;
      await tapOn(tester, find.text('Remind me before the date'));
      await tapOn(tester, find.text('7 days before'));
      await tester.enterText(
        find.widgetWithText(TextField, 'What is it? (optional)'),
        'Mango milk',
      );
      await tapOn(tester, find.text('Set reminder'));
      final saved = native.singleWhere((call) => call.method == 'addReminder');
      final until = DateTime.parse(server.until);
      expect(saved.arguments['title'], 'Mango milk');
      expect(saved.arguments['body'], contains(shortDate(until)));
      expect(
        saved.arguments['at'],
        Reminders.time(until, 7).millisecondsSinceEpoch,
      );
      expect(find.textContaining('Reminder set for'), findsOneWidget);
      expect(server.paths.length, sent);

      final left = await Reminders.all();
      expect(left.single.title, 'Mango milk');
    });

    testWidgets('explains when notifications are off', (tester) async {
      notifications = false;
      await openScan(tester, Pack(), FakeMic());
      await tapOn(tester, find.text('Remind me before the date'));
      await tapOn(tester, find.text('Set reminder'));
      expect(find.textContaining('Notifications are off'), findsOneWidget);
      expect(native.where((call) => call.method == 'addReminder'), isEmpty);
    });

    testWidgets('is not offered for a date that has passed', (tester) async {
      await openScan(tester, Pack(days: -3), FakeMic());
      expect(find.text('Best before: soon.'), findsOneWidget);
      expect(find.text('Remind me before the date'), findsNothing);
    });
  });

  group('share', () {
    testWidgets('sends one picture of what the sheet shows', (tester) async {
      final server = Pack();
      await openScan(tester, server, FakeMic());
      final sent = server.paths.length;
      await tapOn(tester, find.byTooltip('Share'));
      expect(find.textContaining('especially for allergies'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Share'));
        for (var i = 0; i < 100; i++) {
          if (native.any((call) => call.method == 'shareImage')) break;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pumpAndSettle();
      final call = native.singleWhere((call) => call.method == 'shareImage');
      final picture = image.decodePng(call.arguments['png'] as Uint8List)!;
      expect(picture.width, greaterThan(800));
      expect(server.paths.length, sent);
    });

    testWidgets('a missing allergen statement is said to be unclear', (
      tester,
    ) async {
      await openScan(tester, Pack(allergens: false), FakeMic());
      await tapOn(tester, find.byTooltip('Share'));
      expect(
        find.text('Allergen information unclear. Check the pack.'),
        findsNWidgets(2),
      );
    });
  });

  for (final locale in languages.keys) {
    testWidgets('large text fits in $locale', (tester) async {
      SharedPreferences.setMockInitialValues({
        'toured': true,
        'agreed': 'n',
        'language': locale,
      });
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      tester.view
        ..physicalSize = const Size(1080, 2340)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final server = Pack()..speech = true;
      await tester.pumpWidget(
        Uttachathu(
          api: ScanApi(client: MockClient(server.handle)),
          mic: FakeMic(),
        ),
      );
      await tester.pumpAndSettle();
      await tapOn(tester, find.text(wording(locale, 'fixture')));
      await tapOn(tester, find.text(wording(locale, 'countPieces')));
      await tapOn(tester, find.text(wording(locale, 'remind')));
      expect(find.text(wording(locale, 'remindSave')), findsOneWidget);
      Navigator.pop(tester.element(find.byType(ReminderSheet)));
      await tester.pumpAndSettle();
      await tapOn(tester, find.byTooltip(wording(locale, 'share')));
      expect(tester.takeException(), isNull);
    });
  }

  test('error pages from the host are told apart from real replies', () {
    final api = ScanApi(
      client: MockClient((_) async => http.Response('', 200)),
    );
    ScanError error(int status, String body) {
      try {
        api.decode(http.Response(body, status));
      } on ScanError catch (error) {
        return error;
      }
      throw StateError('no error');
    }

    expect(stillStarting(error(502, '<html>')), isTrue);
    expect(stillStarting(error(404, '<html>')), isFalse);
    expect(stillStarting(error(503, jsonEncode({'code': 'busy'}))), isFalse);
  });
}
