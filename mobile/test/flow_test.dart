import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uttachathu/api.dart';
import 'package:uttachathu/ask.dart';
import 'package:uttachathu/copy.dart';
import 'package:uttachathu/language.dart';
import 'package:uttachathu/main.dart';
import 'package:uttachathu/tour.dart';

import 'ask_test.dart' show FakeMic, Server, askField, openScan;

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'toured': true,
      'agreed': 'n',
      'language': 'en-IN',
    }),
  );

  testWidgets('the code is asked for calmly, and a wrong one is explained', (
    tester,
  ) async {
    final server = Server();
    await tester.pumpWidget(
      Uttachathu(
        api: ScanApi(
          client: MockClient((request) async {
            if (request.headers['X-Demo-Key'] == 'right') {
              return server.handle(request);
            }
            return http.Response(jsonEncode({'code': 'access_required'}), 401);
          }),
        ),
        mic: FakeMic(),
      ),
    );
    await tester.pumpAndSettle();
    const wrong = 'That code did not work. Check it and try again.';
    expect(find.text('Enter your code to start.'), findsOneWidget);
    expect(find.text(wrong), findsNothing);

    await tester.enterText(find.byType(TextField), 'nope');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text(wrong), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'right');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Scan the food label'), findsOneWidget);
  });

  group('starting', () {
    final asked = <String?>[];
    Widget app({Completer<void>? hold, String right = 'right'}) => Uttachathu(
      key: UniqueKey(), // a new start each time
      api: ScanApi(
        client: MockClient((request) async {
          asked.add(request.headers['X-Demo-Key']);
          await hold?.future;
          return request.headers['X-Demo-Key'] == right
              ? Server().handle(request)
              : http.Response(jsonEncode({'code': 'access_required'}), 401);
        }),
      ),
      mic: FakeMic(),
    );
    final scanner = find.text('Scan the food label');
    final code = find.text('Enter your code to start.');
    Future<String?> saved() async =>
        (await SharedPreferences.getInstance()).getString('code');

    setUp(asked.clear);

    testWidgets('goes walkthrough, code, notices, then the camera', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'language': 'en-IN'});
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.byType(Tour), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(code, findsOneWidget);
      expect(find.text('Agree'), findsNothing);
      await tester.enterText(find.byType(TextField), 'right');
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(find.text('Agree'), findsOneWidget);
      expect(scanner, findsNothing);
      await tester.tap(find.text('Agree'));
      await tester.pumpAndSettle();
      expect(scanner, findsOneWidget);
    });

    testWidgets('never shows the camera before the code', (tester) async {
      final hold = Completer<void>();
      await tester.pumpWidget(app(hold: hold));
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(scanner, findsNothing);
      }
      hold.complete();
      await tester.pumpAndSettle();
      expect(code, findsOneWidget);
    });

    testWidgets('asks for the code once, and opens on the camera after', (
      tester,
    ) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'right');
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(await saved(), 'right');

      final hold = Completer<void>();
      await tester.pumpWidget(app(hold: hold));
      await tester.pump();
      await tester.pump();
      expect(scanner, findsOneWidget);
      hold.complete();
      await tester.pumpAndSettle();
      expect(scanner, findsOneWidget);
      expect(asked.last, 'right');
    });

    testWidgets('asks again when the saved code stops working', (tester) async {
      SharedPreferences.setMockInitialValues({
        'toured': true,
        'agreed': 'n',
        'language': 'en-IN',
        'code': 'right',
      });
      await tester.pumpWidget(app(right: 'changed'));
      await tester.pumpAndSettle();
      expect(code, findsOneWidget);
      expect(scanner, findsNothing);
      expect(await saved(), isNull);
    });
  });

  testWidgets('the language is chosen from a sheet', (tester) async {
    await tester.pumpWidget(
      Uttachathu(
        api: ScanApi(client: MockClient(Server().handle)),
        mic: FakeMic(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(LanguageButton));
    await tester.pumpAndSettle();
    for (final name in languages.values) {
      expect(
        find.descendant(
          of: find.byType(LanguageSheet),
          matching: find.text(name),
        ),
        findsOneWidget,
      );
    }
    await tester.tap(find.text('हिन्दी'));
    await tester.pumpAndSettle();
    expect(find.byType(LanguageSheet), findsNothing);
    expect(find.text(wording('hi-IN', 'help')), findsOneWidget);
  });

  testWidgets('an expired scan says so and offers a new one', (tester) async {
    final server = Server()
      ..status = 410
      ..failure = {'code': 'expired'};
    await openScan(tester, server, FakeMic());
    await tester.enterText(askField, 'How much sugar?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(
      find.text('This scan has expired. Scan the label again.'),
      findsOneWidget,
    );
    expect(find.byType(AskBar), findsNothing);

    await tester.tap(find.text('Scan another pack').first);
    await tester.pumpAndSettle();
    expect(find.text('Scan the food label'), findsOneWidget);
  });

  testWidgets('the whole pack total is shown first', (tester) async {
    await openScan(tester, Server(), FakeMic());
    expect(find.text('This pack · 250 ml'), findsOneWidget);
    expect(find.text('37.25 g'), findsOneWidget);
    expect(find.text('Of which added sugars: 33.25 g'), findsOneWidget);
    expect(find.text('Calculated: 14.9 g × 250 ml ÷ 100 ml'), findsOneWidget);
    expect(find.text('How much sugar is in it? (250 ml)'), findsOneWidget);
  });

  testWidgets('a pack size without a label asks to be checked', (tester) async {
    await openScan(tester, Server()..guessed = true, FakeMic());
    expect(find.text('This pack · 250 ml'), findsOneWidget);
    expect(find.textContaining('Check that it matches'), findsOneWidget);
  });

  testWidgets('without a pack size, the app asks for that side', (
    tester,
  ) async {
    await openScan(tester, Server()..packed = false, FakeMic());
    expect(find.textContaining('This pack ·'), findsNothing);
    expect(find.textContaining('Pack size not found.'), findsOneWidget);
  });

  testWidgets('back returns to the scanner instead of leaving', (tester) async {
    await openScan(tester, Server(), FakeMic());
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AskBar), findsNothing);
    expect(find.text('Scan the food label'), findsOneWidget);
  });

  testWidgets('the scanner button at the top starts a new scan', (
    tester,
  ) async {
    await openScan(tester, Server(), FakeMic());
    await tester.tap(find.byTooltip('Scan another pack'));
    await tester.pumpAndSettle();
    expect(find.byType(AskBar), findsNothing);
    expect(find.text('Scan the food label'), findsOneWidget);
  });

  testWidgets('a label without ingredients shows what it does say', (
    tester,
  ) async {
    await openScan(tester, Server()..plain = true, FakeMic());
    expect(find.text('On this label'), findsOneWidget);
    expect(find.text('COMMODITY : RAW RICE'), findsOneWidget);
    expect(find.textContaining('No ingredients or nutrition'), findsOneWidget);
  });

  testWidgets('one agreement covers later scans, until the notices change', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'toured': true,
      'agreed': 'older',
      'language': 'en-IN',
    });
    final server = Server();
    await tester.pumpWidget(
      Uttachathu(
        api: ScanApi(client: MockClient(server.handle)),
        mic: FakeMic(),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> scan() async {
      final button = find.text('Open synthetic example');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    for (final notice in ['Photo notice', 'Question notice']) {
      expect(find.text(notice), findsOneWidget);
    }
    expect(find.textContaining('Audio goes to'), findsOneWidget);
    expect(server.paths.where((path) => path.startsWith('POST')), isEmpty);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    await scan();
    await tester.tap(find.text('Agree'));
    await tester.pumpAndSettle();
    expect(find.byType(AskBar), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString('agreed'), 'n');

    await tester.tap(find.byTooltip('Scan another pack'));
    await tester.pumpAndSettle();
    await scan();
    expect(find.text('Agree'), findsNothing);
    expect(find.byType(AskBar), findsOneWidget);

    await tester.tap(find.byTooltip('Scan another pack'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('How it works'));
    await tester.tap(find.text('How it works'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('What you agreed to'));
    await tester.tap(find.text('What you agreed to'));
    await tester.pumpAndSettle();
    expect(find.text('Photo notice'), findsOneWidget);
  });

  testWidgets('the first start walks through the app, once', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'en-IN'});
    await tester.pumpWidget(
      Uttachathu(
        api: ScanApi(client: MockClient(Server().handle)),
        mic: FakeMic(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Know what is in the pack'), findsOneWidget);
    for (final title in [
      'Photograph the back of the pack',
      'One clear photo is enough',
      'What you get',
      'Make it yours',
    ]) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(find.text('Scan my first pack'));
    await tester.pumpAndSettle();
    expect(find.byType(Tour), findsNothing);
    expect((await SharedPreferences.getInstance()).getBool('toured'), isTrue);
    expect(find.text('Scan the food label'), findsNothing);
    await tester.tap(find.text('Agree'));
    await tester.pumpAndSettle();
    expect(find.text('Scan the food label'), findsOneWidget);

    await tester.tap(find.text('How it works'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See the walkthrough again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.byType(HelpPage), findsOneWidget);
  });

  testWidgets('the walkthrough changes language, and waits for no server', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'language': 'en-IN'});
    await tester.pumpWidget(
      Uttachathu(
        api: ScanApi(
          client: MockClient(
            (_) async => http.Response('{"code":"access_required"}', 401),
          ),
        ),
        mic: FakeMic(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('தமிழ்'));
    await tester.tap(find.text('தமிழ்'));
    await tester.pumpAndSettle();
    expect(find.text(wording('ta-IN', 'tourWelcome')), findsOneWidget);
    expect(
      (await SharedPreferences.getInstance()).getString('language'),
      'ta-IN',
    );
  });

  testWidgets('the small panel does not start with the walkthrough', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'language': 'en-IN'});
    await tester.pumpWidget(
      Uttachathu(
        quick: true,
        api: ScanApi(client: MockClient(Server().handle)),
        mic: FakeMic(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Tour), findsNothing);
  });

  for (final locale in languages.keys) {
    testWidgets('the walkthrough and help fit at 200% text in $locale', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(360, 720)
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        MaterialApp(
          home: Tour(
            locale: locale,
            onLanguage: (_) {},
            onFamily: () {},
            onQuick: () {},
          ),
        ),
      );
      for (var page = 1; page < 5; page++) {
        await tester.tap(find.text(wording(locale, 'tourNext')));
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(
        MaterialApp(
          home: HelpPage(
            locale: locale,
            onTour: () {},
            onFamily: () {},
            onQuick: () {},
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the vegetarian mark and the maker are shown', (tester) async {
    await openScan(tester, Server()..extras = true, FakeMic());
    expect(find.text('Vegetarian mark'), findsOneWidget);
    expect(find.text('The pack has the green mark.'), findsOneWidget);
    expect(find.text('Made or packed by'), findsOneWidget);
    expect(find.text('EXAMPLE FOODS'), findsOneWidget);
  });

  testWidgets('the WHO groups are shown, and named as our own', (tester) async {
    await openScan(tester, Server()..who = true, FakeMic());
    expect(find.text('What WHO says'), findsOneWidget);
    expect(find.text('WHO does not grade ingredients.'), findsOneWidget);
    expect(find.text('C'), findsOneWidget);
    expect(find.text('WHO advises limiting'), findsOneWidget);
    expect(find.text('Sugar'), findsOneWidget);
    expect(find.text('less than 50 g a day'), findsOneWidget);
  });

  testWidgets('at the photo limit the app says so', (tester) async {
    await openScan(tester, Server()..photos = 6, FakeMic());
    expect(find.textContaining('the most photos allowed'), findsOneWidget);
    expect(find.byIcon(Icons.add_a_photo_outlined), findsNothing);
  });
}
