import 'package:flutter_test/flutter_test.dart';
import 'package:uttachathu/track.dart';

/// A made-up route: north from a round place, one line a second.
String route({
  String kind = 'run',
  int seconds = 600,
  double speed = 3,
  int from = 0,
  double start = 0,
  bool head = true,
  double Function(int second)? height,
  double accuracy = 5,
}) => [
  if (head) 'h,0,$kind',
  for (var i = 0; i <= seconds; i++)
    'p,${(from + i) * 1000},${(start + i * speed) / 111194.93},77.0,'
        '${height?.call(i) ?? 100},$accuracy',
  '',
].join('\n');

void main() {
  test('distance and time of a steady run', () {
    final track = Track.of(route());
    expect(track.metres, closeTo(1800, 6));
    expect(track.moving(), const Duration(minutes: 10));
    expect(paceText(1800, track.moving()), '5:33');
    expect(speedText(1800, track.moving()), '10.8');
  });

  test('a file read in pieces gives the same as in one go', () {
    final text = route(seconds: 100);
    final track = Track();
    for (var i = 0; i < text.length; i += 7) {
      track.read(text.substring(i, (i + 7).clamp(0, text.length)));
    }
    expect(track.metres, Track.of(text).metres);
  });

  test('a pause counts neither its time nor its distance', () {
    final track = Track.of(
      '${route(seconds: 100)}s,100000\nr,400000\n'
      '${route(seconds: 100, from: 400, start: 2000, head: false)}',
    );
    expect(track.moving(), const Duration(seconds: 200));
    expect(track.metres, closeTo(600, 10));
    expect(track.sections, hasLength(2));
    expect(Track.of('h,0,run\ns,5000\n').paused, isTrue);
  });

  test('time goes on without GPS, up to now', () {
    final track = Track.of('h,0,walk\n');
    expect(
      track.moving(DateTime.fromMillisecondsSinceEpoch(61000)),
      const Duration(seconds: 61),
    );
    expect(track.metres, 0);
  });

  test('vague and impossible places are left out', () {
    final good = route(seconds: 50);
    final odd = good.replaceFirst(
      'p,30000,',
      'p,30000,13.0,77.0,1,5\np,30000,',
    );
    expect(Track.of(odd).metres, closeTo(Track.of(good).metres, 8));
    expect(Track.of(route(accuracy: 60)).metres, 0);
  });

  test('standing still adds nothing', () {
    final lines = [
      'h,0,walk',
      for (var i = 0; i < 300; i++)
        'p,${i * 1000},${12 + (i % 3) * .00001},${77 + (i % 2) * .00001},9,8',
      '',
    ];
    expect(Track.of(lines.join('\n')).metres, 0);
  });

  test('a line cut off by a restart is harmless, and the gap is a pause', () {
    final cut = '${route(seconds: 100)}p,1010';
    final track = Track.of('$cut\n\ns,100000\nr,900000\n');
    expect(track.moving(), const Duration(seconds: 100));
    expect(track.paused, isFalse);
  });

  test('kilometres are timed at their marks', () {
    final splits = Track.of(route(seconds: 800)).splits(1000);
    expect(splits, hasLength(3));
    expect(splits[0].time.inSeconds, closeTo(333, 3));
    expect(splits[1].time.inSeconds, closeTo(333, 3));
    expect(splits[2].metres, closeTo(400, 8));
  });

  test('climb counts real rises and not the noise', () {
    double hill(int i) => 100 + (i < 300 ? i * .1 : 60 - i * .1);
    expect(Track.of(route(height: hill)).climb, closeTo(30, 3));
    expect(Track.of(route(height: (i) => 100 + (i % 2) * 5)).climb, 0);
    expect(Track.of('h,0,run\n').climb, isNull);
  });
}
