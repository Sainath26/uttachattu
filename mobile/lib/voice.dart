import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

/// Plays what the backend reads aloud. Tests use a pretend one.
abstract interface class Voice {
  /// Completes when the audio has ended or was stopped.
  Future<void> play(Uint8List mp3, {required void Function() onStart});
  Future<void> stop();
  void dispose();
}

class PhoneVoice implements Voice {
  AudioPlayer? _player;
  Completer<void>? _ended;

  void _end() {
    if (_ended?.isCompleted == false) _ended!.complete();
  }

  @override
  Future<void> play(Uint8List mp3, {required void Function() onStart}) async {
    _end();
    final ended = _ended = Completer<void>();
    final player = _player ??= AudioPlayer()
      ..onPlayerComplete.listen((_) => _end());
    await player.play(BytesSource(mp3, mimeType: 'audio/mpeg'));
    if (ended.isCompleted) {
      // Stopped while it was still starting.
      if (_ended == ended) await player.stop();
      return;
    }
    onStart();
    await ended.future;
  }

  @override
  Future<void> stop() async {
    _end();
    await _player?.stop();
  }

  @override
  void dispose() {
    _end();
    unawaited(_player?.dispose());
  }
}
