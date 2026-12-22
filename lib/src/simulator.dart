import 'dart:async';
import 'dart:math' as math;

import 'models.dart';

/// A virtual desk + phone for the virtual environment.
///
/// Emits [SensorSample]s at 50 Hz exactly as a real phone lying on a desk
/// would: quiet baseline (gravity on z, room noise around -55 dBFS), with
/// scripted gestures injected on demand. The detector cannot tell these
/// samples from live ones, so everything the UI does in the simulator is
/// exactly what it would do on a real phone.
///
/// Gestures:
/// * [tap] — one short knock on the desk next to the phone.
/// * [doubleTap] — two knocks ~220 ms apart.
/// * [knock] — a harder tap (bigger vibration + louder sound).
/// * [clap] — loud sound, phone does not move.
/// * [scrollDown] / [scrollUp] — rubbing the desk for ~650 ms; the rub
///   pushes the dominant accelerometer axis one way or the other.
/// * [shake] — hard sustained shaking for ~700 ms.
/// * [backgroundNoise] — a short burst of room noise below the tap
///   threshold; the detector must ignore it.
class SimulatedSensorSource {
  SimulatedSensorSource();

  final _controller = StreamController<SensorSample>.broadcast();
  Stream<SensorSample> get stream => _controller.stream;

  Timer? _timer;
  bool get running => _timer != null;

  // The gesture currently being played, as a queue of sample modifiers.
  final List<_Gesture> _queue = [];
  _Gesture? _active;
  int _activeIndex = 0;
  DateTime _startedAt = DateTime.now();
  int _tick = 0;

  final _random = math.Random(42);

  void start() {
    if (running) return;
    _startedAt = DateTime.now();
    _tick = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 20), (_) => _emit());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    stop();
    _controller.close();
  }

  void tap() => _enqueue(_Gesture.tap());
  void doubleTap() => _enqueue(_Gesture.doubleTap());
  void knock() => _enqueue(_Gesture.knock());
  void clap() => _enqueue(_Gesture.clap());
  void scrollDown() => _enqueue(_Gesture.scroll(down: true));
  void scrollUp() => _enqueue(_Gesture.scroll(down: false));
  void shake() => _enqueue(_Gesture.shake());
  void backgroundNoise() => _enqueue(_Gesture.noise());

  void _enqueue(_Gesture gesture) {
    _queue.add(gesture);
  }

  void _emit() {
    _tick++;
    final now = _startedAt.add(Duration(milliseconds: _tick * 20));
    if (_active == null && _queue.isNotEmpty) {
      _active = _queue.removeAt(0);
      _activeIndex = 0;
    }
    var ax = 0.0;
    var ay = 0.0;
    var az = 9.81;
    var db = -55.0 + _random.nextDouble() * 3;

    final gesture = _active;
    if (gesture != null) {
      final frame = gesture.frames[_activeIndex];
      ax = frame.ax;
      ay = frame.ay;
      az = frame.az;
      db = frame.db;
      _activeIndex++;
      if (_activeIndex >= gesture.frames.length) _active = null;
    } else {
      // Idle micro-jitter so the meters are alive, never a tap.
      ax = (_random.nextDouble() - 0.5) * 0.08;
      ay = (_random.nextDouble() - 0.5) * 0.08;
      az = 9.81 + (_random.nextDouble() - 0.5) * 0.08;
    }

    _controller.add(
      SensorSample(time: now, ax: ax, ay: ay, az: az, db: db),
    );
  }
}

class _Frame {
  const _Frame(this.ax, this.ay, this.az, this.db);
  final double ax;
  final double ay;
  final double az;
  final double db;
}

class _Gesture {
  _Gesture(this.frames);

  factory _Gesture.tap() {
    return _Gesture([
      const _Frame(0.4, 0.2, 15.8, -22),
      const _Frame(0.3, 0.1, 14.2, -26),
      const _Frame(0, 0, 9.81, -48),
    ]);
  }

  factory _Gesture.knock() {
    return _Gesture([
      const _Frame(0.8, 0.4, 19.5, -15),
      const _Frame(0.6, 0.3, 17.0, -20),
      const _Frame(0, 0, 9.81, -48),
    ]);
  }

  factory _Gesture.doubleTap() {
    // Two taps, ~220 ms apart (11 frames at 20 ms).
    final frames = <_Frame>[
      const _Frame(0.4, 0.2, 15.8, -22),
      const _Frame(0.3, 0.1, 14.2, -26),
      const _Frame(0, 0, 9.81, -48),
    ];
    for (var i = 0; i < 8; i++) {
      frames.add(const _Frame(0, 0, 9.81, -55));
    }
    frames.addAll(const [
      _Frame(0.4, 0.2, 15.8, -22),
      _Frame(0.3, 0.1, 14.2, -26),
      _Frame(0, 0, 9.81, -48),
    ]);
    return _Gesture(frames);
  }

  factory _Gesture.clap() {
    return _Gesture([
      const _Frame(0, 0, 9.81, -12),
      const _Frame(0, 0, 9.81, -16),
      const _Frame(0, 0, 9.81, -48),
    ]);
  }

  factory _Gesture.scroll({required bool down}) {
    // ~650 ms of moderate rubbing. The dominant axis bias sets direction:
    // +x = down, -x = up (same convention the detector uses).
    final frames = <_Frame>[];
    final bias = down ? 1.8 : -1.8;
    for (var i = 0; i < 32; i++) {
      final wobble = math.sin(i * 0.9) * 2.5;
      frames.add(_Frame(bias + wobble * 0.3, wobble * 0.4, 9.81 + wobble, -38));
    }
    return _Gesture(frames);
  }

  factory _Gesture.shake() {
    final frames = <_Frame>[];
    for (var i = 0; i < 35; i++) {
      final wobble = math.sin(i * 1.3) * 6.5;
      frames.add(_Frame(wobble, wobble * 0.5, 9.81 + wobble * 0.6, -30));
    }
    return _Gesture(frames);
  }

  factory _Gesture.noise() {
    // Room noise: louder than idle, but below every gesture threshold.
    final frames = <_Frame>[];
    for (var i = 0; i < 15; i++) {
      frames.add(const _Frame(0.2, 0.1, 10.4, -42));
    }
    return _Gesture(frames);
  }

  final List<_Frame> frames;
}
