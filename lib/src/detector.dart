import 'dart:math' as math;

import 'models.dart';

/// Turns a stream of [SensorSample]s into [ListenEvent]s.
///
/// Pure Dart, no Flutter, no plugins — so it can be unit-tested with
/// synthetic samples and run identically on simulated and live input.
///
/// How it tells gestures apart:
/// * **Tap / knock** — a short, sharp spike in vibration (and usually a
///   sound transient too): high peak, back to quiet within ~160 ms.
/// * **Double tap** — two such spikes within [Tuning.doubleTapWindow].
/// * **Clap** — a loud sound spike with almost no vibration.
/// * **Scroll** — sustained moderate vibration (rubbing the desk / phone)
///   for at least [Tuning.scrollMinDuration]; direction is estimated from
///   the dominant accelerometer axis while rubbing.
/// * **Shake** — sustained hard vibration.
/// * Anything below the thresholds, or a single long rumble that is
///   neither a spike nor a rub, is ignored as noise.
class VibrationDetector {
  VibrationDetector({this.tuning = Tuning.defaults});

  Tuning tuning;

  /// Resting acceleration magnitude, tracked slowly so the detector adapts
  /// to the phone lying flat (9.81), tilted, or in a pocket.
  double _baseline = 9.81;

  /// Recent (time, deviation) pairs, kept for ~600 ms for RMS windows.
  final List<_Point> _window = [];

  // Spike tracking.
  bool _inSpike = false;
  DateTime? _spikeStart;
  double _spikePeakDev = 0;
  double _spikePeakDb = -60;

  // Sustained-motion tracking.
  DateTime? _sustainedStart;
  DateTime? _lastScrollAt;
  DateTime? _lastShakeAt;
  DateTime? _lastTapAt;
  DateTime? _lastEventAt;

  /// Feed one sample. Returns an event when a gesture completes, else null.
  /// At most one event per call; callers should drain in sample order.
  ListenEvent? add(SensorSample sample) {
    final dev = (sample.magnitude - _baseline).abs();

    // Track the resting baseline only while things are quiet, so a tap
    // does not drag the baseline up with it.
    if (dev < 0.5) {
      _baseline = _baseline * 0.98 + sample.magnitude * 0.02;
    }

    _window.add(_Point(sample.time, dev, sample.ax, sample.ay));
    final cutoff = sample.time.subtract(const Duration(milliseconds: 600));
    while (_window.isNotEmpty && _window.first.time.isBefore(cutoff)) {
      _window.removeAt(0);
    }

    // --- sustained motion (scroll / shake) -------------------------------
    final sustained = _checkSustained(sample, dev);
    if (sustained != null) return sustained;

    // --- spike tracking (tap / clap) --------------------------------------
    final loud = sample.db >= tuning.tapDbThreshold;
    final hard = dev >= tuning.effectiveTapThreshold;
    final veryLoud = sample.db >= tuning.clapDbThreshold;

    if (!_inSpike && (hard || (loud && dev >= 0.8) || veryLoud)) {
      _inSpike = true;
      _spikeStart = sample.time;
      _spikePeakDev = dev;
      _spikePeakDb = sample.db;
      return null;
    }
    if (_inSpike) {
      _spikePeakDev = math.max(_spikePeakDev, dev);
      _spikePeakDb = math.max(_spikePeakDb, sample.db);
      final quietAgain = dev < tuning.effectiveTapThreshold * 0.5 &&
          sample.db < tuning.tapDbThreshold - 6;
      final tooLong = sample.time.difference(_spikeStart!).inMilliseconds > 400;
      if (quietAgain || tooLong) {
        final event = _closeSpike(sample.time);
        _inSpike = false;
        return event;
      }
    }
    return null;
  }

  ListenEvent? _closeSpike(DateTime now) {
    final durationMs = now.difference(_spikeStart!).inMilliseconds;
    final peakDev = _spikePeakDev;
    final peakDb = _spikePeakDb;
    _spikeStart = null;

    // A spike that lasts too long is a rub/shake, not a tap — the
    // sustained logic owns those.
    if (durationMs > 180) return null;
    if (_lastEventAt != null &&
        now.difference(_lastEventAt!).inMilliseconds <
            tuning.cooldown.inMilliseconds) {
      return null;
    }

    // Clap: loud sound, barely any vibration.
    if (peakDb >= tuning.clapDbThreshold && peakDev < 1.5) {
      _lastEventAt = now;
      return ListenEvent(
        kind: ListenEventKind.clap,
        time: now,
        confidence: _clamp((peakDb + 30) / 18, 0.3, 1),
        peakDeviation: peakDev,
        peakDb: peakDb,
      );
    }

    if (peakDev < tuning.effectiveTapThreshold && peakDb < tuning.tapDbThreshold) {
      return null;
    }

    // Double tap: a second tap soon after the first.
    final isDouble = _lastTapAt != null &&
        now.difference(_lastTapAt!).inMilliseconds <=
            tuning.doubleTapWindow.inMilliseconds;
    _lastTapAt = now;
    _lastEventAt = now;
    return ListenEvent(
      kind: isDouble ? ListenEventKind.doubleTap : ListenEventKind.tap,
      time: now,
      confidence: _clamp(peakDev / (tuning.effectiveTapThreshold * 2), 0.3, 1),
      peakDeviation: peakDev,
      peakDb: peakDb,
    );
  }

  ListenEvent? _checkSustained(SensorSample sample, double dev) {
    final now = sample.time;
    // Sustained motion is judged on the last 300 ms only, and only when
    // most of that window is actually active. An isolated tap spike has
    // a high RMS (one huge sample) but a low activity density, so it
    // must never be mistaken for a rub — that was a real bug: a tap
    // used to be followed by a phantom Scroll ~250 ms later.
    final (rms, density) = _recentStats(const Duration(milliseconds: 300));
    final isSustained =
        rms >= tuning.scrollRmsThreshold && density >= 0.25;

    if (isSustained && _sustainedStart == null) {
      _sustainedStart = now;
    } else if (!isSustained) {
      _sustainedStart = null;
    }
    if (_sustainedStart == null) return null;

    final sustainedMs = now.difference(_sustainedStart!).inMilliseconds;
    if (sustainedMs < tuning.scrollMinDuration.inMilliseconds) return null;
    // A spike in progress is a tap, not a rub.
    if (_inSpike) return null;

    // Shake: much harder, sustained.
    if (rms >= tuning.shakeRmsThreshold) {
      if (_lastShakeAt != null &&
          now.difference(_lastShakeAt!).inMilliseconds < 800) {
        return null;
      }
      _lastShakeAt = now;
      _lastEventAt = now;
      _sustainedStart = null;
      return ListenEvent(
        kind: ListenEventKind.shake,
        time: now,
        confidence: _clamp(rms / (tuning.shakeRmsThreshold * 2), 0.3, 1),
        peakDeviation: rms,
        peakDb: sample.db,
      );
    }

    // Scroll: fire at most once per 400 ms while rubbing continues.
    if (_lastScrollAt != null &&
        now.difference(_lastScrollAt!).inMilliseconds < 400) {
      return null;
    }
    _lastScrollAt = now;
    _lastEventAt = now;

    // Direction estimate: the dominant axis while rubbing. Rubbing
    // "down" the desk pushes +x on a flat phone; the simulator uses the
    // same convention, and on a real phone this is a best-effort estimate
    // — the UI labels it as estimated.
    final meanAx = _window.map((p) => p.ax).fold(0.0, (a, b) => a + b) /
        math.max(1, _window.length);
    final meanAy = _window.map((p) => p.ay).fold(0.0, (a, b) => a + b) /
        math.max(1, _window.length);
    final scrollDown = meanAx.abs() >= meanAy.abs() ? meanAx >= 0 : meanAy >= 0;

    return ListenEvent(
      kind: ListenEventKind.scroll,
      time: now,
      confidence: _clamp(rms / (tuning.scrollRmsThreshold * 2.5), 0.3, 1),
      scrollDown: scrollDown,
      peakDeviation: rms,
      peakDb: sample.db,
    );
  }

  /// (RMS vibration, fraction of samples with dev >= 0.8) over the last
  /// [span] of samples in [_window].
  (double, double) _recentStats(Duration span) {
    if (_window.isEmpty) return (0, 0);
    final cutoff = _window.last.time.subtract(span);
    final recent = _window.where((p) => !p.time.isBefore(cutoff)).toList();
    if (recent.isEmpty) return (0, 0);
    var sum = 0.0;
    var active = 0;
    for (final p in recent) {
      sum += p.dev * p.dev;
      if (p.dev >= 0.8) active++;
    }
    return (math.sqrt(sum / recent.length), active / recent.length);
  }

  double _clamp(double v, double lo, double hi) =>
      v < lo ? lo : (v > hi ? hi : v);

  /// Current vibration deviation of the latest sample, for the live meter.
  /// Kept simple: recomputed by callers from the sample itself.
  void reset() {
    _baseline = 9.81;
    _window.clear();
    _inSpike = false;
    _spikeStart = null;
    _sustainedStart = null;
    _lastScrollAt = null;
    _lastShakeAt = null;
    _lastTapAt = null;
    _lastEventAt = null;
  }
}

class _Point {
  _Point(this.time, this.dev, this.ax, this.ay);
  final DateTime time;
  final double dev;
  final double ax;
  final double ay;
}
