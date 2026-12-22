import 'dart:math' as math;

/// Shared data types for Lisen.
///
/// The detector, the simulator and the live (phone) sensor source all speak
/// in [SensorSample]s and [ListenEvent]s, so the same pipeline runs in the
/// virtual environment (simulated samples) and on a real phone (microphone +
/// accelerometer) with no code change in the UI.

/// One fused sensor reading: accelerometer (m/s^2, gravity included) plus
/// the current microphone level in dBFS (0 = loudest, -60 = near silence).
class SensorSample {
  const SensorSample({
    required this.time,
    required this.ax,
    required this.ay,
    required this.az,
    required this.db,
    this.source = 'sim',
  });

  final DateTime time;
  final double ax;
  final double ay;
  final double az;

  /// Microphone level in dBFS. -60 means silence / no mic data.
  final double db;
  final String source;

  /// Magnitude of the acceleration vector, in m/s^2. ~9.81 when still.
  double get magnitude => math.sqrt(ax * ax + ay * ay + az * az);

  factory SensorSample.quiet([DateTime? time]) => SensorSample(
        time: time ?? DateTime.now(),
        ax: 0,
        ay: 0,
        az: 9.81,
        db: -58,
      );
}

/// What the detector heard / felt.
enum ListenEventKind {
  /// One short desk tap / knock.
  tap,

  /// Two taps close together.
  doubleTap,

  /// A sharp sound with almost no vibration (a clap).
  clap,

  /// Sustained rubbing / vibration — a scroll gesture.
  scroll,

  /// Sustained hard shaking.
  shake,
}

/// A classified gesture, with the evidence that produced it.
class ListenEvent {
  const ListenEvent({
    required this.kind,
    required this.time,
    required this.confidence,
    this.scrollDown = true,
    this.peakDeviation = 0,
    this.peakDb = -60,
  });

  final ListenEventKind kind;
  final DateTime time;

  /// 0..1, how clearly the signal matched the gesture.
  final double confidence;

  /// For [ListenEventKind.scroll]: estimated direction.
  final bool scrollDown;

  /// Strongest vibration deviation (m/s^2) seen in this gesture.
  final double peakDeviation;

  /// Loudest mic level (dBFS) seen in this gesture.
  final double peakDb;

  String get label {
    switch (kind) {
      case ListenEventKind.tap:
        return 'Tap';
      case ListenEventKind.doubleTap:
        return 'Double tap';
      case ListenEventKind.clap:
        return 'Clap';
      case ListenEventKind.scroll:
        return scrollDown ? 'Scroll down' : 'Scroll up';
      case ListenEventKind.shake:
        return 'Shake';
    }
  }
}

/// What a [ListenEvent] does in the app.
enum LisenAction {
  /// Click / activate the focused item.
  click,

  /// Open the focused item.
  open,

  /// Move focus and scroll the list.
  scroll,

  /// Toggle listening on / off.
  toggleListening,

  /// Clear the selection and go back to the top.
  reset,
}

extension ListenEventAction on ListenEvent {
  LisenAction get action {
    switch (kind) {
      case ListenEventKind.tap:
        return LisenAction.click;
      case ListenEventKind.doubleTap:
        return LisenAction.open;
      case ListenEventKind.clap:
        return LisenAction.toggleListening;
      case ListenEventKind.scroll:
        return LisenAction.scroll;
      case ListenEventKind.shake:
        return LisenAction.reset;
    }
  }

  String get actionLabel {
    switch (action) {
      case LisenAction.click:
        return 'click';
      case LisenAction.open:
        return 'open';
      case LisenAction.scroll:
        return 'scroll';
      case LisenAction.toggleListening:
        return 'toggle listening';
      case LisenAction.reset:
        return 'reset';
    }
  }
}

/// Tunable detector settings. All thresholds are exposed in the UI so the
/// app can be tuned to a real desk / phone / room instead of guessing.
class Tuning {
  const Tuning({
    this.sensitivity = 0.6,
    this.tapAccelThreshold = 3.5,
    this.tapDbThreshold = -28,
    this.clapDbThreshold = -18,
    this.doubleTapWindow = const Duration(milliseconds: 380),
    this.scrollRmsThreshold = 1.2,
    this.scrollMinDuration = const Duration(milliseconds: 250),
    this.shakeRmsThreshold = 3.0,
    this.cooldown = const Duration(milliseconds: 120),
  });

  /// 0..1. Higher = reacts to lighter taps. Scales the accel threshold.
  final double sensitivity;

  /// Vibration spike (m/s^2 above the resting baseline) that counts as a tap.
  final double tapAccelThreshold;

  /// Mic level (dBFS) that counts as a tap/clap transient.
  final double tapDbThreshold;

  /// Mic level (dBFS) for a clap: loud sound, almost no vibration.
  final double clapDbThreshold;

  /// Max gap between two taps to count as a double tap.
  final Duration doubleTapWindow;

  /// Sustained RMS vibration (m/s^2) that counts as a scroll rub.
  final double scrollRmsThreshold;

  /// How long the rub must last before it counts as a scroll.
  final Duration scrollMinDuration;

  /// Sustained RMS vibration (m/s^2) that counts as a shake.
  final double shakeRmsThreshold;

  /// Quiet time after an event before another tap can fire.
  final Duration cooldown;

  static const Tuning defaults = Tuning();

  /// Effective tap threshold after sensitivity is applied: sensitivity 1
  /// lowers the threshold by 40%, sensitivity 0 raises it by 40%.
  double get effectiveTapThreshold =>
      tapAccelThreshold * (1.4 - 0.8 * sensitivity);

  Tuning copyWith({
    double? sensitivity,
    double? tapAccelThreshold,
    double? tapDbThreshold,
    double? clapDbThreshold,
    Duration? doubleTapWindow,
    double? scrollRmsThreshold,
    Duration? scrollMinDuration,
    double? shakeRmsThreshold,
    Duration? cooldown,
  }) {
    return Tuning(
      sensitivity: sensitivity ?? this.sensitivity,
      tapAccelThreshold: tapAccelThreshold ?? this.tapAccelThreshold,
      tapDbThreshold: tapDbThreshold ?? this.tapDbThreshold,
      clapDbThreshold: clapDbThreshold ?? this.clapDbThreshold,
      doubleTapWindow: doubleTapWindow ?? this.doubleTapWindow,
      scrollRmsThreshold: scrollRmsThreshold ?? this.scrollRmsThreshold,
      scrollMinDuration: scrollMinDuration ?? this.scrollMinDuration,
      shakeRmsThreshold: shakeRmsThreshold ?? this.shakeRmsThreshold,
      cooldown: cooldown ?? this.cooldown,
    );
  }
}
