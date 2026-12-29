import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'diary_look.dart';

/// How a dish is usually counted. The server uses the same words.
const dishUnits = ['piece', 'slice', 'bowl', 'plate', 'cup', 'glass', 'spoon'];

/// What Sarvam AI expects of one piece, bowl or plate of a dish.
class Dish {
  const Dish({
    required this.unit,
    required this.kcal,
    this.grams,
    this.count = 1,
  });
  final String unit;

  /// Of one [unit], as is [grams].
  final double kcal;
  final int? grams;

  /// How many were named, such as 2 in "2 dosas".
  final double count;
}

/// Asks the server about a dish. Null when it is not a food, or when the person
/// did not enter the access code. Throws when there is no answer.
Future<Dish?> lookUp(
  BuildContext context,
  Diary diary,
  ScanApi api,
  String name,
) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString('code') ?? '';
  if (saved.isNotEmpty) api.accessKey = saved;
  Record? server;
  for (var left = 6; server == null; left--) {
    try {
      server = await api.capabilities();
    } on ScanError catch (error) {
      if (error.code == 'access_required') {
        if (!context.mounted) return null;
        final code = await askCode(
          context,
          diary,
          wrong: api.accessKey != null,
        );
        if (code == null) return null;
        api.accessKey = code;
        continue;
      }
      if (!stillStarting(error) || left <= 1) rethrow;
      await Future<void>.delayed(const Duration(seconds: 3));
    } catch (error) {
      if (!stillStarting(error) || left <= 1) rethrow;
    }
  }
  await prefs.setString('code', api.accessKey ?? '');
  // A server from before this feature cannot help.
  if (server['dishes'] != true) throw const ScanError('dish_unavailable');
  final found = await api.dish(name, server['noticeRevision'] as String);
  if (found['known'] != true || !dishUnits.contains(found['unit'])) return null;
  return Dish(
    unit: found['unit'] as String,
    kcal: (found['kcal'] as num).toDouble(),
    grams: (found['grams'] as num).round(),
    count: (found['count'] as num).toDouble(),
  );
}

/// The access code, for someone who has not scanned anything yet.
Future<String?> askCode(
  BuildContext context,
  Diary diary, {
  required bool wrong,
}) async {
  final field = TextEditingController();
  final code = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(diary.tr('access')),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(diary.tr(wrong ? 'accessWrong' : 'accessHelp')),
            const SizedBox(height: 14),
            TextField(
              controller: field,
              autofocus: true,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.go,
              onSubmitted: (text) => Navigator.pop(context, text),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(diary.tr('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, field.text),
          child: Text(diary.tr('connect')),
        ),
      ],
    ),
  );
  final clean = code?.trim() ?? '';
  return clean.isEmpty ? null : clean;
}
