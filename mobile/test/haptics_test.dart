import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uttachathu/haptics.dart';

import 'ask_test.dart' show FakeMic, Server, micButton, openScan;

const done = 'HapticFeedbackType.successNotification';
const error = 'HapticFeedbackType.errorNotification';
const tick = 'HapticFeedbackType.selectionClick';
const light = 'HapticFeedbackType.lightImpact';
const medium = 'HapticFeedbackType.mediumImpact';
const heavy = 'HapticFeedbackType.heavyImpact';

/// Notes when recording starts among the signals.
class LoggingMic extends FakeMic {
  LoggingMic(this.log);
  final List<String> log;

  @override
  Future<void> start(void Function(double level) onLevel) {
    log.add('recording');
    return super.start(onLevel);
  }

  @override
  Future<Uint8List> stop() {
    log.add('recorded');
    return super.stop();
  }
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const host = MethodChannel('uttachathu/host');
  late List<String> felt;

  void android(int? version) => messenger.setMockMethodCallHandler(
    host,
    version == null ? null : (_) async => version,
  );

  setUp(() async {
    felt = [];
    SharedPreferences.setMockInitialValues({
      'guided': true,
      'agreed': 'n',
      'language': 'en-IN',
      'micAsked': true,
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        felt.add('${call.arguments ?? 'vibrate'}');
      }
      return null;
    });
    android(34);
    await Haptics.prepare();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    android(null);
  });

  Future<void> type(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), 'How much sugar?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
  }

  testWidgets('a finished scan and an answer are each felt once', (
    tester,
  ) async {
    await openScan(tester, Server(), FakeMic());
    expect(felt, [done]);
    await type(tester);
    expect(felt, [done, done]);
  });

  testWidgets('a failed question feels different', (tester) async {
    await openScan(tester, Server()..status = 503, FakeMic());
    felt.clear();
    await type(tester);
    expect(felt, [error]);
  });

  testWidgets('voice: the tick ends before recording starts', (tester) async {
    await openScan(tester, Server(), LoggingMic(felt));
    felt.clear();
    final press = await tester.startGesture(tester.getCenter(micButton));
    await tester.pump();
    await tester.pump();
    expect(felt, [tick]);
    await tester.pump(Haptics.settle);
    expect(felt, [tick, 'recording']);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await press.up();
    await tester.pumpAndSettle();
    expect(felt, [tick, 'recording', light, 'recorded', done]);
  });

  testWidgets('voice: sliding away is felt as cancelled', (tester) async {
    await openScan(tester, Server(), FakeMic());
    felt.clear();
    final press = await tester.startGesture(tester.getCenter(micButton));
    await tester.pump();
    await tester.pump();
    await press.moveBy(const Offset(-150, 0));
    await press.up();
    await tester.pumpAndSettle();
    expect(felt, [tick, medium]);
  });

  testWidgets('choosing an amount is a light tick', (tester) async {
    await openScan(tester, Server(), FakeMic());
    felt.clear();
    final chip = find.byType(ChoiceChip).first;
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(felt, [tick]);
  });

  testWidgets('ticking a condition is a light tick', (tester) async {
    await openScan(tester, Server(), FakeMic());
    felt.clear();
    await tester.tap(find.text('Who is it for?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a person'));
    await tester.pumpAndSettle();
    expect(felt, isEmpty);
    await tester.tap(find.widgetWithText(FilterChip, 'Diabetes'));
    await tester.pumpAndSettle();
    expect(felt, [tick]);
  });

  testWidgets('what is in the food never changes the signal', (tester) async {
    for (final server in [
      Server(),
      Server()..plain = true,
      Server()..who = true,
      Server()..packed = false,
    ]) {
      felt.clear();
      await tester.pumpWidget(const SizedBox());
      await openScan(tester, server, FakeMic());
      expect(felt, [done]);
    }
  });

  test('Android before 11 gets signals that it has', () async {
    android(29);
    await Haptics.prepare();
    Haptics.resultReady();
    Haptics.failed();
    await Future<void>.delayed(Duration.zero);
    expect(felt, [heavy, 'vibrate']);
  });
}
