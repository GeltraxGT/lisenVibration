import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:lisen/src/detector.dart';
import 'package:lisen/src/models.dart';

DateTime _t(int ms) =>
    DateTime.fromMillisecondsSinceEpoch(1700000000000 + ms);

SensorSample _s(int ms, {double ax = 0, double ay = 0, double az = 9.81, double db = -55}) =>
    SensorSample(time: _t(ms), ax: ax, ay: ay, az: az, db: db);

/// Feed samples, collect every event the detector emits.
List<ListenEvent> _feed(VibrationDetector d, List<SensorSample> samples) {
  final events = <ListenEvent>[];
  for (final s in samples) {
    final e = d.add(s);
    if (e != null) events.add(e);
  }
  return events;
}

List<SensorSample> _quiet(int fromMs, int count, {double db = -55}) =>
    List.generate(count, (i) => _s(fromMs + i * 20, db: db));

List<SensorSample> _tapAt(int ms) => [
      _s(ms, ax: 0.4, ay: 0.2, az: 15.8, db: -22),
      _s(ms + 20, ax: 0.3, ay: 0.1, az: 14.2, db: -26),
      _s(ms + 40, db: -48),
    ];

void main() {
  test('single desk tap is detected as a Tap', () {
    final d = VibrationDetector();
    final events = _feed(d, [
      ..._quiet(0, 10),
      ..._tapAt(200),
      ..._quiet(260, 10),
    ]);
    expect(events.map((e) => e.kind), [ListenEventKind.tap]);
    expect(events.first.action, LisenAction.click);
  });

  test('harder knock is also a Tap', () {
    final d = VibrationDetector();
    final events = _feed(d, [
      ..._quiet(0, 10),
      _s(200, ax: 0.8, ay: 0.4, az: 19.5, db: -15),
      _s(220, ax: 0.6, ay: 0.3, az: 17.0, db: -20),
      ..._quiet(260, 10),
    ]);
    expect(events.map((e) => e.kind), [ListenEventKind.tap]);
  });

  test('two taps close together become Tap then DoubleTap', () {
    final d = VibrationDetector();
    final events = _feed(d, [
      ..._quiet(0, 10),
      ..._tapAt(200),
      ..._quiet(260, 8),
      ..._tapAt(420),
      ..._quiet(480, 10),
    ]);
    expect(
      events.map((e) => e.kind),
      [ListenEventKind.tap, ListenEventKind.doubleTap],
    );
    expect(events.last.action, LisenAction.open);
  });

  test('two taps far apart are two separate Taps', () {
    final d = VibrationDetector();
    final events = _feed(d, [
      ..._quiet(0, 10),
      ..._tapAt(200),
      ..._quiet(260, 30),
      ..._tapAt(900),
      ..._quiet(960, 10),
    ]);
    expect(
      events.map((e) => e.kind),
      [ListenEventKind.tap, ListenEventKind.tap],
    );
  });

  test('loud sound with no vibration is a Clap', () {
    final d = VibrationDetector();
    final events = _feed(d, [
      ..._quiet(0, 10),
      _s(200, db: -12),
      _s(220, db: -16),
      ..._quiet(260, 10),
    ]);
    expect(events.map((e) => e.kind), [ListenEventKind.clap]);
    expect(events.first.action, LisenAction.toggleListening);
  });

  test('sustained rubbing is a Scroll, direction from the rub', () {
    final d = VibrationDetector();
    final rubDown = List<SensorSample>.generate(32, (i) {
      final wobble = [0.0, 2.5, 0.0, -2.5][i % 4];
      return _s(200 + i * 20, ax: 1.8, ay: 0, az: 9.81 + wobble, db: -38);
    });
    final events = _feed(d, [..._quiet(0, 10), ...rubDown, ..._quiet(900, 5)]);
    expect(events.map((e) => e.kind), contains(ListenEventKind.scroll));
    expect(events.firstWhere((e) => e.kind == ListenEventKind.scroll).scrollDown,
        isTrue);
    expect(events.first.action, LisenAction.scroll);
  });

  test('sustained hard shaking is a Shake', () {
    final d = VibrationDetector();
    final shake = List<SensorSample>.generate(35, (i) {
      final wobble = math.sin(i * 1.3) * 9.0;
      return _s(200 + i * 20, ax: wobble, ay: wobble * 0.5, az: 9.81 + wobble * 0.6, db: -30);
    });
    final events = _feed(d, [..._quiet(0, 10), ...shake, ..._quiet(950, 5)]);
    expect(events.map((e) => e.kind), contains(ListenEventKind.shake));
  });

  test('room noise below threshold produces no event', () {
    final d = VibrationDetector();
    final noise = List<SensorSample>.generate(
      15,
      (i) => _s(200 + i * 20, ax: 0.2, ay: 0.1, az: 10.4, db: -42),
    );
    final events = _feed(d, [..._quiet(0, 10), ...noise, ..._quiet(600, 10)]);
    expect(events, isEmpty);
  });

  test('higher sensitivity lowers the effective tap threshold', () {
    const low = Tuning(sensitivity: 0.2);
    const high = Tuning(sensitivity: 1.0);
    expect(high.effectiveTapThreshold, lessThan(low.effectiveTapThreshold));
    expect(high.effectiveTapThreshold,
        lessThan(Tuning.defaults.effectiveTapThreshold));
  });
}
