import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uttachathu/api.dart';
import 'package:uttachathu/ask.dart';
import 'package:uttachathu/copy.dart';
import 'package:uttachathu/main.dart';
import 'package:uttachathu/mic.dart';
import 'package:uttachathu/profiles.dart';

class FakeMic implements Mic {
  FakeMic({this.granted = true, this.known = true});
  bool granted;

  /// Whether Android was already asked for the microphone before this test.
  bool known;
  int asked = 0, started = 0, stopped = 0, cancelled = 0, settings = 0;

  @override
  Future<bool> allowed({required bool ask}) async {
    if (ask) asked++;
    return granted && (known || asked > 0);
  }

  @override
  Future<void> start(void Function(double level) onLevel) async {
    started++;
    onLevel(.5);
  }

  @override
  Future<Uint8List> stop() async {
    stopped++;
    return wavFile(Uint8List(3200));
  }

  @override
  Future<void> cancel() async => cancelled++;
  @override
  Future<void> openSettings() async => settings++;
  @override
  void dispose() {}
}

/// A pretend backend that records what the app sends.
class Server {
  final List<Record> questions = [];
  final List<String> paths = [];
  String locale = 'en-IN';
  int answers = 0;
  int status = 200;
  Map<String, Object> failure = {'code': 'answer_unavailable'};
  Completer<void>? hold;
  bool voice = true;
  bool speech = false;
  bool packed = true;
  bool guessed = false;
  bool plain = false;
  bool extras = false;
  bool who = false;

  /// What it knows about a dish. Null for a server without that feature.
  Record? dish = {
    'known': true,
    'unit': 'piece',
    'count': 2,
    'grams': 90,
    'kcal': 153,
  };
  final List<Record> dishes = [];
  String? code; // the access code it wants
  int photos = 1;
  Completer<void>? speechHold;

  Record scan(String locale) => {
    'scanId': 's',
    'revision': 3,
    'state': 'ready',
    'panels': [
      for (var i = 1; i <= photos; i++) {'id': 'p$i'},
    ],
    'pendingSections': <Object>[],
    'locale': locale,
    'facts': [
      {
        'id': 'p1:4',
        'panelId': 'p1',
        'original': 'Total Sugars · 14.9 g · Per 100 ml',
        'region': [.1, .5, .9, .8],
      },
    ],
    'nutrients': plain
        ? <Object>[]
        : [
            {
              'id': 'p1:4',
              'nutrientId': 'totalSugars',
              'amount': '14.9',
              'unit': 'g',
              'basisKind': 'quantity',
              'basisQuantity': '100',
              'basisUnit': 'ml',
              'comparison': null,
            },
            {
              'id': 'p1:5',
              'nutrientId': 'transFat',
              'amount': '0.1',
              'unit': 'g',
              'basisKind': 'quantity',
              'basisQuantity': '100',
              'basisUnit': 'ml',
              'comparison': 'lessThan',
            },
          ],
    'packs': [
      if (packed)
        {'id': 'p1:2', 'quantity': '250', 'unit': 'ml', 'inferred': guessed},
    ],
    'packTotals': [
      if (packed)
        for (final (id, nutrient, amount) in [
          ('p1:4', 'totalSugars', '37.25'),
          ('p1:6', 'addedSugars', '33.25'),
        ])
          {
            'id': id,
            'nutrientId': nutrient,
            'displayAmount': amount,
            'unit': 'g',
            'quantity': '250',
            'quantityUnit': 'ml',
          },
    ],
    'derived': <Object>[],
    'issues': <Object>[],
    'conflicts': <Object>[],
    'ingredientItems': [
      {
        'id': 'i1',
        'text': 'Acidity regulator (INS 330)',
        'translation': null,
        'factId': 'p1:0',
        'explained': true,
      },
    ],
    'localizedSections': [
      if (who)
        {
          'id': 'who',
          'kind': 'who',
          'text': 'C',
          'original': 'C',
          'untranslated': <Object>[],
          'playback': false,
          'about': 'WHO does not grade ingredients.',
          'rest': '',
          'groups': [
            {
              'group': 'C',
              'title': 'WHO advises limiting',
              'rows': [
                {
                  'name': 'Sugar',
                  'note': 'less than 50 g a day',
                  'title': 'WHO healthy diet',
                },
              ],
            },
          ],
        },
      if (extras)
        for (final (kind, text) in [
          ('diet', 'The pack has the green mark.'),
          ('maker', 'EXAMPLE FOODS'),
        ])
          {
            'id': kind,
            'kind': kind,
            'text': text,
            'original': text,
            'untranslated': <Object>[],
            'playback': false,
          },
      {
        'id': plain ? 'details' : 'p1:0',
        'kind': plain ? 'details' : 'ingredients',
        'text': plain
            ? 'COMMODITY : RAW RICE'
            : 'Water, Acidity regulator (INS 330)',
        'original': 'Ingredients: Water, Acidity regulator (INS 330)',
        'untranslated': <Object>[],
        'playback': false,
      },
    ],
    'suggestions': ['sugar_pack', 'allergens', 'diabetes'],
  };

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    paths.add('${request.method} $path');
    http.Response json(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json'},
    );
    if (code != null && request.headers['X-Demo-Key'] != code) {
      return json({'code': 'access_required'}, 401);
    }
    if (path.endsWith('/dishes')) {
      dishes.add(jsonDecode(request.body) as Record);
      return status == 200 ? json(dish!) : json(failure, status);
    }
    if (path.endsWith('/capabilities')) {
      final all = languages.keys.toList();
      return json({
        'textLocales': all,
        'speechLocales': speech ? all : <String>[],
        'questionLocales': all,
        'voiceLocales': voice ? all : <String>[],
        'noticeRevision': 'n',
        if (dish != null) 'dishes': true,
        'photoNotice': 'Photo notice',
        'questionNotice': 'Question notice',
        'voiceNotice': 'Audio goes to the test server.',
        'fixture': true,
      });
    }
    if (path.endsWith('/speech')) {
      await speechHold?.future;
      return json({'code': 'speech_unavailable'}, 503);
    }
    if (path.endsWith('/transcriptions')) {
      return status == 200
          ? json({'transcript': 'How much sugar?', 'locale': 'en-IN'})
          : json(failure, status);
    }
    if (path.endsWith('/questions')) {
      questions.add(jsonDecode(request.body) as Record);
      await hold?.future;
      if (status != 200) return json(failure, status);
      answers++;
      return json({
        'answerId': 'q$answers',
        'status': 'answered',
        'playback': speech,
        'understood': {
          'topic': 'nutrient_amount',
          'conditions': <String>[],
          'nutrients': ['total_sugars'],
          'target': 'none',
          'portion': {'kind': 'whole_pack', 'quantity': '250', 'unit': 'ml'},
        },
        'sentences': [
          {
            'text': 'Answer number $answers.',
            'origin': 'calculated',
            'factIds': ['p1:4'],
            'referenceIds': <String>[],
          },
        ],
        'references': [
          {
            'id': 'x',
            'title': 'WHO healthy diet',
            'url': 'https://example.org',
          },
        ],
      });
    }
    if (path.endsWith('/explanations')) {
      return json({
        'available': true,
        'text': 'Controls sourness.',
        'draft': false,
        'references': [
          {'id': 'ins-330', 'title': 'Additive list', 'url': 'https://e.org'},
        ],
      });
    }
    if (path.endsWith('/v1/scans')) {
      return json({'scanId': 's', 'accessToken': 't', 'revision': 1}, 202);
    }
    if (request.method == 'DELETE') return http.Response('', 204);
    if (request.method == 'PATCH') {
      locale =
          (jsonDecode(request.body) as Record)['locale'] as String? ?? locale;
    }
    return json(scan(locale));
  }
}

Future<void> openScan(WidgetTester tester, Server server, Mic mic) async {
  await tester.pumpWidget(
    Uttachathu(
      api: ScanApi(client: MockClient(server.handle)),
      mic: mic,
    ),
  );
  await tester.pumpAndSettle();
  final button = find.text(wording('en-IN', 'fixture'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
  expect(find.byType(AskBar), findsOneWidget);
}

Future<void> tapSuggestion(WidgetTester tester, String locale) async {
  final chip = find.textContaining(wording(locale, 's_sugar_pack'));
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  // At 200% the chip can be wider than the screen, so tap its visible start.
  await tester.tapAt(tester.getTopLeft(chip) + const Offset(20, 10));
}

/// The question box. The amount to eat is typed in a box of its own.
Finder get askField =>
    find.descendant(of: find.byType(AskBar), matching: find.byType(TextField));

Finder get micButton => find.byIcon(Icons.mic);

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'toured': true,
      'agreed': 'n',
      'language': 'en-IN',
    }),
  );

  testWidgets('typed question, answer, follow-up and proof', (tester) async {
    final server = Server();
    await openScan(tester, server, FakeMic());
    await tester.enterText(askField, 'How much sugar?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(find.text('Answer number 1.'), findsOneWidget);
    expect(
      find.text('Understood as: Total sugars · Whole pack 250 ml'),
      findsOneWidget,
    );
    expect(find.text('WHO healthy diet'), findsOneWidget);
    expect(server.questions.single.containsKey('followsAnswerId'), isFalse);

    await tester.ensureVisible(find.text('Answer number 1.'));
    await tester.tap(find.text('Answer number 1.'));
    await tester.pumpAndSettle();
    expect(find.text('Total Sugars · 14.9 g · Per 100 ml'), findsOneWidget);
    expect(find.byType(OutlinedPhoto), findsOneWidget);
    Navigator.of(tester.element(find.byType(ProofSheet))).pop();
    await tester.pumpAndSettle();

    await tester.enterText(askField, 'And half?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(server.questions.last['followsAnswerId'], 'q1');
    expect(find.text('Answer number 1.'), findsOneWidget);
    expect(find.text('Answer number 2.'), findsOneWidget);
  });

  testWidgets('read-aloud loads once however often it is tapped', (
    tester,
  ) async {
    final server = Server()
      ..speech = true
      ..speechHold = Completer<void>();
    await openScan(tester, server, FakeMic());
    await tester.enterText(askField, 'How much sugar?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    final button = find.descendant(
      of: find.byType(AnswerCard),
      matching: find.byType(ListenButton),
    );
    final spinner = find.descendant(
      of: button,
      matching: find.byType(CircularProgressIndicator),
    );
    int requests() =>
        server.paths.where((path) => path.endsWith('/speech')).length;

    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    final label = find.descendant(of: button, matching: find.text('Listen'));
    // Two taps before the screen can redraw, then one on the spinner.
    await tester.tap(label);
    await tester.tap(label);
    await tester.pump();
    expect(spinner, findsOneWidget);
    await tester.tap(label);
    await tester.pump();
    expect(requests(), 1);

    // A failure ends the loading state, so it can be tried again.
    server.speechHold!.complete();
    await tester.pumpAndSettle();
    expect(spinner, findsNothing);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(requests(), 2);
  });

  testWidgets('a suggestion works, and a failure can be retried', (
    tester,
  ) async {
    final server = Server()..status = 503;
    await openScan(tester, server, FakeMic());
    await tapSuggestion(tester, 'en-IN');
    await tester.pumpAndSettle();
    expect(find.text("I couldn't answer that just now."), findsOneWidget);
    server.status = 200;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Answer number 1.'), findsOneWidget);
    expect(server.questions.last['suggestion'], 'sugar_pack');
    expect(server.questions.last.containsKey('text'), isFalse);
  });

  testWidgets('editing a pending question discards its answer', (tester) async {
    final server = Server()..hold = Completer<void>();
    await openScan(tester, server, FakeMic());
    await tester.enterText(askField, 'How much suger?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    final edit = find.byTooltip('Edit question');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    server.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AnswerCard), findsNothing);
    expect(find.text('How much suger?'), findsOneWidget);
  });

  testWidgets('voice: Android asks first, then hold, then release to send', (
    tester,
  ) async {
    final server = Server();
    final mic = FakeMic(known: false);
    await openScan(tester, server, mic);
    await tester.tap(micButton);
    await tester.pumpAndSettle();
    expect(find.textContaining('Audio goes to'), findsNothing);
    expect(mic.asked, 1);
    expect(mic.started, 0);

    final press = await tester.startGesture(tester.getCenter(micButton));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Listening…'), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await press.up();
    await tester.pumpAndSettle();
    expect(mic.stopped, 1);
    expect(server.questions.single['text'], 'How much sugar?');
    expect(find.text('Answer number 1.'), findsOneWidget);
  });

  testWidgets('voice: short press and sliding away send nothing', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'toured': true,
      'language': 'en-IN',
      'agreed': 'n',
      'micAsked': true,
    });
    final server = Server();
    final mic = FakeMic();
    await openScan(tester, server, mic);
    var press = await tester.startGesture(tester.getCenter(micButton));
    await tester.pump();
    await tester.pump();
    await press.up();
    await tester.pumpAndSettle();
    expect(find.text('Hold to talk'), findsOneWidget);

    press = await tester.startGesture(tester.getCenter(micButton));
    await tester.pump();
    await tester.pump();
    await press.moveBy(const Offset(-150, 0));
    await tester.pumpAndSettle();
    await press.up();
    await tester.pumpAndSettle();
    expect(mic.started, 2);
    expect(mic.cancelled, 2);
    expect(mic.stopped, 0);
    expect(server.paths.where((p) => p.endsWith('transcriptions')), isEmpty);
  });

  testWidgets('voice: refused permission keeps typing and links to settings', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'toured': true,
      'language': 'en-IN',
      'agreed': 'n',
      'micAsked': true,
    });
    final mic = FakeMic(granted: false);
    await openScan(tester, Server(), mic);
    await tester.tap(micButton);
    await tester.pumpAndSettle();
    expect(mic.asked, 0, reason: 'never asks again by itself');
    await tester.tap(find.text('Open settings'));
    expect(mic.settings, 1);
    expect(askField, findsOneWidget);
  });

  testWidgets('no microphone button when voice is off', (tester) async {
    await openScan(tester, Server()..voice = false, FakeMic());
    expect(micButton, findsNothing);
    expect(askField, findsOneWidget);
  });

  testWidgets('a profile sends its codes and never the name', (tester) async {
    final server = Server();
    await openScan(tester, server, FakeMic());
    await tester.tap(find.text('Who is it for?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a person'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Raghavan');
    await tester.tap(find.widgetWithText(FilterChip, 'Diabetes'));
    await tester.tap(find.widgetWithText(FilterChip, 'Milk'));
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('For: Raghavan'), findsOneWidget);
    await tapSuggestion(tester, 'en-IN');
    await tester.pumpAndSettle();
    expect(server.questions.single['profile'], {
      'conditions': ['diabetes'],
      'allergens': ['a_milk'],
    });
    expect(jsonEncode(server.questions), isNot(contains('Raghavan')));
    expect((await People.load()).single.name, 'Raghavan');

    final next = find.text('Scan another pack');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    final again = find.text(wording('en-IN', 'fixture'));
    await tester.ensureVisible(again);
    await tester.tap(again);
    await tester.pumpAndSettle();
    expect(find.text('Who is it for?'), findsOneWidget);
    expect(find.byType(AnswerCard), findsNothing);
  });

  testWidgets('deleting a person asks once', (tester) async {
    await People.save([const Person(id: 'one', name: 'Amma')]);
    await openScan(tester, Server(), FakeMic());
    await tester.tap(find.text('Who is it for?'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit: Amma'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Delete'));
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(await People.load(), isEmpty);
  });

  testWidgets('ingredient explanation names its source', (tester) async {
    await openScan(tester, Server(), FakeMic());
    final chip = find.widgetWithText(ActionChip, 'Acidity regulator (INS 330)');
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.textContaining('Controls sourness.'), findsOneWidget);
    expect(find.textContaining('Additive list'), findsOneWidget);
    expect(find.text('<0.1 g'), findsOneWidget);
  });

  for (final locale in languages.keys) {
    testWidgets('no overflow at 200% text on a small phone: $locale', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'toured': true,
        'agreed': 'n',
        'language': locale,
      });
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final server = Server();
      await tester.pumpWidget(
        Uttachathu(
          api: ScanApi(client: MockClient(server.handle)),
          mic: FakeMic(),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.text(wording(locale, 'fixture'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tapSuggestion(tester, locale);
      await tester.pumpAndSettle();
      expect(find.byType(AnswerCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('recordings are 16 kHz mono WAV', () {
    final wav = wavFile(Uint8List(32000));
    final head = ByteData.sublistView(wav);
    expect(utf8.decode(wav.sublist(0, 4)), 'RIFF');
    expect(head.getUint16(22, Endian.little), 1);
    expect(head.getUint32(24, Endian.little), 16000);
    expect(head.getUint32(40, Endian.little), 32000);
    expect(wav.length, 32044);
  });
}
