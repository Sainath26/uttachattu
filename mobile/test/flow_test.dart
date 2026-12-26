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
  setUp(() => SharedPreferences.setMockInitialValues({'language': 'en-IN'}));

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
}
