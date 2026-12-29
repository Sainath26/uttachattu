import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

typedef Record = Map<String, dynamic>;

String newRequestId() {
  final random = Random.secure();
  return base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
}

class ScanError implements Exception {
  const ScanError(this.code);
  final String code;
}

/// The server forgets a scan after a few minutes. The first code is sent just
/// after that, and the second once the scan is completely gone.
String failure(Object error) =>
    error is ScanError &&
        const {'expired', 'scan_access_required'}.contains(error.code)
    ? 'expired'
    : 'unavailable';

/// The host stops an unused server. Until it is running again, calls time out
/// or get the host's own error page.
bool stillStarting(Object error) =>
    error is TimeoutException || error is ScanError && error.code == 'starting';

class ScanApi {
  ScanApi({http.Client? client}) : _client = client ?? http.Client();

  // Android debug verification uses adb reverse to reach the local backend.
  static const base = String.fromEnvironment(
    'UTTACHATHU_API',
    defaultValue: 'http://127.0.0.1:8000',
  );
  final http.Client _client;
  final clientId = newRequestId();
  String? accessKey;

  /// When the server last answered. After a long gap it may have stopped.
  DateTime? lastReply;

  Map<String, String> headers([String? token]) => {
    if (token != null) 'Authorization': 'Bearer $token',
    'X-Demo-Key': ?accessKey,
  };

  Future<Record> _record(Future<http.Response> future) async {
    final response = await future.timeout(const Duration(seconds: 15));
    return decode(response);
  }

  Record decode(http.Response response) {
    final Record decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Record;
    } catch (_) {
      throw ScanError(response.statusCode >= 500 ? 'starting' : 'unavailable');
    }
    lastReply = DateTime.now();
    if (response.statusCode >= 400) {
      throw ScanError(decoded['code'] as String? ?? 'unavailable');
    }
    return decoded;
  }

  Future<Record> capabilities() => _record(
    _client.get(Uri.parse('$base/v1/capabilities'), headers: headers()),
  );

  /// Typical calories of one piece or bowl. Only the dish's name is sent.
  Future<Record> dish(String text, String notice) => _record(
    _client.post(
      Uri.parse('$base/v1/dishes'),
      headers: {...headers(), 'Content-Type': 'application/json'},
      body: jsonEncode({'text': text, 'noticeRevision': notice}),
    ),
  );

  Future<Record> upload({
    required Uint8List jpeg,
    required String locale,
    required String notice,
    String? scanId,
    String? token,
    int? revision,
  }) async {
    final path = scanId == null ? 'scans' : 'scans/$scanId/panels';
    // The same ID each time, so that a photo which did arrive counts once.
    final requestId = newRequestId();
    http.MultipartRequest build() =>
        http.MultipartRequest('POST', Uri.parse('$base/v1/$path'))
          ..headers.addAll(headers(token))
          ..fields.addAll({
            'locale': locale,
            'noticeRevision': notice,
            'requestId': requestId,
            'clientId': clientId,
            if (revision != null) 'revision': '$revision',
          })
          ..files.add(
            http.MultipartFile.fromBytes(
              'photo',
              jpeg,
              filename: 'label.jpg',
              contentType: MediaType('image', 'jpeg'),
            ),
          );
    Future<Record> send() async {
      final response = await _client
          .send(build())
          .timeout(const Duration(seconds: 25));
      return _record(http.Response.fromStream(response));
    }

    try {
      return await send();
    } on http.ClientException {
      // The signal is often weak inside a shop.
      await Future<void>.delayed(const Duration(seconds: 1));
      return send();
    }
  }

  Future<Record> snapshot(String id, String token) => _record(
    _client.get(Uri.parse('$base/v1/scans/$id'), headers: headers(token)),
  );

  Future<Record> change(String id, String token, String notice, Record body) =>
      _record(
        _client.patch(
          Uri.parse('$base/v1/scans/$id'),
          headers: {
            ...headers(token),
            'Content-Type': 'application/json',
            'X-Notice-Revision': notice,
          },
          body: jsonEncode({'requestId': newRequestId(), ...body}),
        ),
      );

  Future<Record> explain(String id, String token, Record body) => _record(
    _client.post(
      Uri.parse('$base/v1/scans/$id/explanations'),
      headers: {...headers(token), 'Content-Type': 'application/json'},
      body: jsonEncode({'requestId': newRequestId(), ...body}),
    ),
  );

  Future<Record> ask(String id, String token, Record body) => _record(
    _client.post(
      Uri.parse('$base/v1/scans/$id/questions'),
      headers: {...headers(token), 'Content-Type': 'application/json'},
      body: jsonEncode({'requestId': newRequestId(), ...body}),
    ),
  );

  Future<Record> transcribe(
    String id,
    String token,
    Record fields,
    Uint8List wav,
  ) async {
    final request =
        http.MultipartRequest(
            'POST',
            Uri.parse('$base/v1/scans/$id/transcriptions'),
          )
          ..headers.addAll(headers(token))
          ..fields.addAll({
            for (final entry in fields.entries) entry.key: '${entry.value}',
            'requestId': newRequestId(),
          })
          ..files.add(
            http.MultipartFile.fromBytes(
              'audio',
              wav,
              filename: 'question.wav',
              contentType: MediaType('audio', 'wav'),
            ),
          );
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 12));
    return _record(http.Response.fromStream(response));
  }

  Future<Uint8List> speech(String id, String token, Record body) async {
    final reply = await _client
        .post(
          Uri.parse('$base/v1/scans/$id/speech'),
          headers: {...headers(token), 'Content-Type': 'application/json'},
          body: jsonEncode({'requestId': newRequestId(), ...body}),
        )
        .timeout(const Duration(seconds: 15));
    if (reply.statusCode >= 400) decode(reply);
    return reply.bodyBytes;
  }

  Future<void> delete(String id, String token) async {
    await _client
        .delete(Uri.parse('$base/v1/scans/$id'), headers: headers(token))
        .timeout(const Duration(seconds: 3));
  }

  void dispose() => _client.close();
}
