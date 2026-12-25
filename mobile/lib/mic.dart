import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:record/record.dart';

const micSampleRate = 16000;

/// Records one spoken question. Tests replace this with a fake.
abstract class Mic {
  Future<bool> allowed({required bool ask});
  Future<void> start(void Function(double level) onLevel);

  /// Returns the recording as a WAV file.
  Future<Uint8List> stop();
  Future<void> cancel();
  Future<void> openSettings();
  void dispose();
}

/// Keeps the audio in memory, so no recording is ever written to storage.
class PhoneMic implements Mic {
  static const host = MethodChannel('uttachathu/host');
  AudioRecorder? recorder;
  StreamSubscription<Uint8List>? sound;
  final heard = BytesBuilder();

  AudioRecorder get _recorder => recorder ??= AudioRecorder();

  @override
  Future<bool> allowed({required bool ask}) =>
      _recorder.hasPermission(request: ask);

  @override
  Future<void> start(void Function(double level) onLevel) async {
    heard.clear();
    final stream = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: micSampleRate,
        numChannels: 1,
        noiseSuppress: true,
      ),
    );
    sound = stream.listen((part) {
      heard.add(part);
      onLevel(loudness(part));
    });
  }

  @override
  Future<Uint8List> stop() async {
    await _recorder.stop();
    await sound?.cancel();
    sound = null;
    return wavFile(heard.takeBytes());
  }

  @override
  Future<void> cancel() async {
    await sound?.cancel();
    sound = null;
    heard.clear();
    await recorder?.cancel();
  }

  @override
  Future<void> openSettings() => host.invokeMethod<void>('openSettings');

  @override
  void dispose() {
    unawaited(sound?.cancel());
    unawaited(recorder?.dispose());
  }
}

double loudness(Uint8List pcm) {
  final data = ByteData.sublistView(pcm);
  var peak = 0;
  for (var i = 0; i + 1 < pcm.length; i += 32) {
    peak = max(peak, data.getInt16(i, Endian.little).abs());
  }
  return min(1, peak / 12000);
}

Uint8List wavFile(Uint8List pcm) {
  final head = ByteData(44);
  void text(int at, String value) {
    for (var i = 0; i < 4; i++) {
      head.setUint8(at + i, value.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  head.setUint32(4, 36 + pcm.length, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  head
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, micSampleRate, Endian.little)
    ..setUint32(28, micSampleRate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  head.setUint32(40, pcm.length, Endian.little);
  return (BytesBuilder()
        ..add(head.buffer.asUint8List())
        ..add(pcm))
      .takeBytes();
}
