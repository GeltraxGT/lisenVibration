import 'package:flutter_test/flutter_test.dart';
import 'package:lisen/src/detector.dart';
import 'package:lisen/src/models.dart';
import 'package:lisen/src/simulator.dart';

/// End-to-end through the virtual desk: simulator samples -> detector ->
/// events. This is the same pipeline the UI runs in the virtual environment.
Future<List<ListenEvent>> _play(
  SimulatedSensorSource sim,
  void Function() gesture,
) async {
  final detector = VibrationDetector();
  final events = <ListenEvent>[];
  final sub = sim.stream.listen((sample) {
    final e = detector.add(sample);
    if (e != null) events.add(e);
  });
  sim.start();
  await Future<void>.delayed(const Duration(milliseconds: 200));
  gesture();
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  await sub.cancel();
  sim.stop();
  return events;
}

void main() {
  test('simulated tap reaches the detector as Tap', () async {
    final sim = SimulatedSensorSource();
    final events = await _play(sim, sim.tap);
    expect(events.map((e) => e.kind), contains(ListenEventKind.tap));
    sim.dispose();
  });

  test('simulated double tap reaches the detector as DoubleTap', () async {
    final sim = SimulatedSensorSource();
    final events = await _play(sim, sim.doubleTap);
    expect(events.map((e) => e.kind), contains(ListenEventKind.doubleTap));
    sim.dispose();
  });

  test('simulated clap reaches the detector as Clap', () async {
    final sim = SimulatedSensorSource();
    final events = await _play(sim, sim.clap);
    expect(events.map((e) => e.kind), contains(ListenEventKind.clap));
    sim.dispose();
  });

  test('simulated scroll down reaches the detector as Scroll down',
      () async {
    final sim = SimulatedSensorSource();
    final events = await _play(sim, sim.scrollDown);
    final scrolls =
        events.where((e) => e.kind == ListenEventKind.scroll).toList();
    expect(scrolls, isNotEmpty);
    expect(scrolls.first.scrollDown, isTrue);
    sim.dispose();
  });

  test('simulated scroll up reaches the detector as Scroll up', () async {
    final sim = SimulatedSensorSource();
    final events = await _play(sim, sim.scrollUp);
    final scrolls =
        events.where((e) => e.kind == ListenEventKind.scroll).toList();
    expect(scrolls, isNotEmpty);
    expect(scrolls.first.scrollDown, isFalse);
    sim.dispose();
  });

  test('simulated background noise produces no event', () async {
    final sim = SimulatedSensorSource();
    final events = await _play(sim, sim.backgroundNoise);
    expect(events, isEmpty);
    sim.dispose();
  });
}
