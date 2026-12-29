import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as image;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uttachathu/api.dart';
import 'package:uttachathu/copy.dart';
import 'package:uttachathu/main.dart';

void main() {
  testWidgets('a chosen photo is cropped and shown for approval', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'toured': true,
      'language': 'en-IN',
    });
    const picker = MethodChannel('plugins.flutter.io/image_picker');
    final folder = Directory.systemTemp.createTempSync('uttachathu_photo');
    addTearDown(() => folder.deleteSync(recursive: true));
    final photo = File('${folder.path}/photo.jpg')
      ..writeAsBytesSync(
        image.encodeJpg(
          image.Image(width: 200, height: 300)
            ..clear(image.ColorRgb8(200, 200, 200)),
        ),
      );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      picker,
      (_) async => photo.path,
    );
    final api = ScanApi(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'noticeRevision': 'n1',
            'photoNotice': 'Notice',
            'fixture': true,
            'textLocales': ['en-IN'],
          }),
          200,
        ),
      ),
    );
    await tester.pumpWidget(Uttachathu(api: api));
    await tester.pumpAndSettle();
    // Looking around first is fine. Sending the photo asks again.
    await tester.tap(find.text(wording('en-IN', 'notNow')));
    await tester.pumpAndSettle();

    // With no camera here, the app offers the gallery once that is reported.
    // A busy computer can take a while, so this waits for the button itself.
    final gallery = find.text(wording('en-IN', 'gallery'));
    for (var i = 0; i < 100 && gallery.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
    }

    // Cropping runs in a real isolate, so it needs real time.
    await tester.runAsync(() async {
      await tester.tap(gallery);
      for (var i = 0; i < 100 && photo.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();

    expect(photo.existsSync(), isFalse, reason: 'the cached copy is removed');
    expect(find.text(wording('en-IN', 'error')), findsNothing);
    expect(find.text('Notice'), findsNothing);

    // Nothing is sent until the shopper agrees, and refusing keeps the photo.
    await tester.tap(find.text('Send photo'));
    await tester.pumpAndSettle();
    expect(find.text('Notice'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Send photo'), findsOneWidget);
  });
}
