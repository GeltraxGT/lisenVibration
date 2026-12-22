import 'dart:async';
import 'dart:io';

import 'package:record/record.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'models.dart';

/// The real phone sensor source: accelerometer from `sensors_plus` and
/// microphone level from `record`.
///
/// Both streams are fused into one [SensorSample] stream at the
/// accelerometer's rate, carrying the latest mic level with each sample.
/// On a phone the app needs microphone permission (declared in
/// AndroidManifest.xml / Info.plist); without it, [start] throws and the
/// UI falls back to the simulator with the error shown.
///
/// Not used in the virtual environment: there is no mic or accelerometer
/// in this VM, so `flutter test` and the web build run on the simulator.
class LiveSensorSource {
  LiveSensorSource();

  final _controller = StreamController<SensorSample>.broadcast();
  Stream<SensorSample> get stream => _controller.stream;

  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<Amplitude>? _ampSub;
  StreamSubscription<dynamic>? _pcmSub;

  double _lastDb = -60;
  bool get running => _accelSub != null;
  String? error;

  Future<void> start() async {
    if (running) return;
    error = null;
    try {
      final hasMic = await _recorder.hasPermission();
      if (!hasMic) {
        throw StateError(
          'Microphone permission not granted. Allow it in system settings.',
        );
      }
      // Stream mode: PCM bytes are discarded, we only need the level.
      // Amplitude events arrive while recording is active.
      final pcm = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          echoCancel: false,
          noiseSuppress: false,
        ),
      );
      _pcmSub = pcm.listen((_) {}, onError: (_) {});
      _ampSub = _recorder
          .onAmplitudeChanged(const Duration(milliseconds: 50))
          .listen((a) => _lastDb = a.current);

      _accelSub = accelerometerEventStream().listen((e) {
        _controller.add(
          SensorSample(
            time: DateTime.now(),
            ax: e.x,
            ay: e.y,
            az: e.z,
            db: _lastDb,
            source: 'live',
          ),
        );
      }, onError: (Object e) {
        error = 'Accelerometer unavailable: $e';
      });
    } catch (e) {
      await stop();
      error = e.toString();
      rethrow;
    }
  }

  Future<void> stop() async {
    await _accelSub?.cancel();
    await _ampSub?.cancel();
    await _pcmSub?.cancel();
    _accelSub = null;
    _ampSub = null;
    _pcmSub = null;
    try {
      await _recorder.stop();
    } catch (_) {
      // Already stopped / never started.
    }
  }

  void dispose() {
    unawaited(stop());
    _controller.close();
  }

  /// A writable path for file-based recording, if ever needed.
  static String tempPath() =>
      '${Directory.systemTemp.path}/lisen-listen.wav';
}
