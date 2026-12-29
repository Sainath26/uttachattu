import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uttachathu/portion.dart';
import 'package:uttachathu/ruler.dart';

Future<void> open(WidgetTester tester, String size) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PortionPanel(
            locale: 'en-IN',
            pack: {'quantity': size, 'unit': 'g'},
            totals: [
              {
                'nutrientId': 'totalSugars',
                'amount': size,
                'displayAmount': size,
                'unit': 'g',
              },
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  const host = MethodChannel('uttachathu/host');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late List<String> felt;

  setUp(() {
    felt = [];
    messenger.setMockMethodCallHandler(host, (call) async {
      felt.add((call.arguments as Map)['name'] as String);
      return true;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(host, null));

  Ruler ruler(WidgetTester tester) => tester.widget(find.byType(Ruler));

  testWidgets('a slow drag reaches every gram of a 60 g pack', (tester) async {
    await open(tester, '60');
    expect(ruler(tester).steps, 60);
    final seen = <int>[];
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(Ruler)),
    );
    await finger.moveBy(const Offset(-20, 0));
    for (var i = 0; i < 24; i++) {
      await finger.moveBy(const Offset(-6, 0));
      await tester.pump(const Duration(milliseconds: 30));
      seen.add(ruler(tester).value.round());
    }
    await finger.up();
    await tester.pumpAndSettle();
    final from = seen.first, to = seen.last;
    expect(seen.toSet(), {for (var g = from; g <= to; g++) g});
    expect(seen, contains(40));
    expect(felt, contains('notch'));
    expect(felt, contains('notchMajor'));
  });

  testWidgets('a flick comes to rest on a whole gram', (tester) async {
    await open(tester, '200');
    await tester.fling(find.byType(Ruler), const Offset(-120, 0), 900);
    await tester.pumpAndSettle();
    final at = ruler(tester).value;
    expect(at, greaterThan(105));
    expect(at, closeTo(at.roundToDouble(), 1e-6));
    final place = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(Ruler),
            matching: find.byType(Scrollable),
          ),
        )
        .position
        .pixels;
    expect(place / 12, closeTo(at, .01));
  });

  testWidgets('a number can be typed, up to the whole pack', (tester) async {
    await open(tester, '60');
    await tester.enterText(find.byType(TextField).first, '40');
    await tester.pumpAndSettle();
    expect(find.text('40 g'), findsOneWidget); // its sugar
    await tester.enterText(find.byType(TextField).first, '900');
    await tester.pumpAndSettle();
    expect(ruler(tester).value, 60);
  });

  testWidgets('a quarter is exact, also between two marks', (tester) async {
    await open(tester, '250');
    await tester.tap(find.text('A quarter of the pack'));
    await tester.pumpAndSettle();
    expect(ruler(tester).value, 62.5);
    expect(find.text('62.5 g'), findsOneWidget);
  });

  testWidgets('a large sack goes in tens', (tester) async {
    await open(tester, '26000');
    expect(ruler(tester).steps, 2600);
    expect(ruler(tester).every, 10);
  });
}
