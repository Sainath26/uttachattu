import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uttachathu/api.dart';
import 'package:uttachathu/ask.dart';
import 'package:uttachathu/main.dart';

import 'ask_test.dart' show FakeMic, Server, openScan;

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'guided': true,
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

  testWidgets('an expired scan says so and offers a new one', (tester) async {
    final server = Server()
      ..status = 410
      ..failure = {'code': 'expired'};
    await openScan(tester, server, FakeMic());
    await tester.enterText(find.byType(TextField), 'How much sugar?');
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
      'guided': true,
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

    await scan();
    for (final notice in ['Photo notice', 'Question notice']) {
      expect(find.text(notice), findsOneWidget);
    }
    expect(find.textContaining('Audio goes to'), findsOneWidget);
    expect(server.paths.where((path) => path.startsWith('POST')), isEmpty);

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
    await tester.ensureVisible(find.byTooltip('How to scan'));
    await tester.tap(find.byTooltip('How to scan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('What you agreed to'));
    await tester.pumpAndSettle();
    expect(find.text('Photo notice'), findsOneWidget);
  });

  testWidgets('the guide is shown once, and again from the help button', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'language': 'en-IN'});
    await tester.pumpWidget(
      Uttachathu(
        api: ScanApi(client: MockClient(Server().handle)),
        mic: FakeMic(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('How to scan'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('How to scan'), findsNothing);
    expect((await SharedPreferences.getInstance()).getBool('guided'), isTrue);

    await tester.tap(find.byTooltip('How to scan'));
    await tester.pumpAndSettle();
    expect(find.text('Got it'), findsOneWidget);
  });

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
