import 'dart:async';

import 'package:flutter/material.dart';

import 'src/detector.dart';
import 'src/live_source.dart';
import 'src/models.dart';
import 'src/simulator.dart';

void main() => runApp(const LisenApp());

enum SourceMode { simulator, live }

class LisenApp extends StatelessWidget {
  const LisenApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Lisen',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const LisenHomePage(),
    );
  }
}

class LisenHomePage extends StatefulWidget {
  const LisenHomePage({super.key});

  @override
  State<LisenHomePage> createState() => _LisenHomePageState();
}

class _LisenHomePageState extends State<LisenHomePage> {
  final _detector = VibrationDetector();
  final _sim = SimulatedSensorSource();
  final _live = LiveSensorSource();
  StreamSubscription<SensorSample>? _sub;

  var _mode = SourceMode.simulator;
  var _listening = true;
  var _tuning = Tuning.defaults;

  SensorSample? _lastSample;
  final List<ListenEvent> _events = [];
  final List<String> _log = [];

  final _scrollController = ScrollController();
  int _selected = -1;
  int _opened = -1;
  final Map<int, int> _tapCounts = {};
  int _flashIndex = -1;

  String _status = 'Simulator: virtual desk. Tap a gesture below.';

  static const _items = [
    'Buy oat milk', 'Call the plumber', 'Finish Lisen README',
    'Water the plants', 'Book train tickets', 'Read 20 pages',
    'Pay electricity bill', 'Gym — legs day', 'Reply to Anamika',
    'Backup photos', 'Clean the desk', 'Plan weekend trip',
    'Fix the wobbly chair', 'Order printer ink', 'Learn a riff',
    'Meal prep for Monday', 'Charge the earbuds', 'Water filter change',
    'Renew domain', 'Sketch the app icon', 'Call mom', 'Tidy cables',
    'Write journal', 'Check flight prices',
  ];

  @override
  void initState() {
    super.initState();
    _detector.tuning = _tuning;
    _sim.start();
    _listenTo(_sim.stream);
  }

  void _listenTo(Stream<SensorSample> stream) {
    _sub?.cancel();
    _sub = stream.listen((sample) {
      if (!mounted) return;
      final event = _detector.add(sample);
      setState(() => _lastSample = sample);
      if (event != null) _onEvent(event);
    });
  }

  void _onEvent(ListenEvent event) {
    setState(() {
      _events.insert(0, event);
      if (_events.length > 30) _events.removeLast();
    });
    _applyEvent(event);
  }

  void _applyEvent(ListenEvent event) {
    // Clap is the wake word: it toggles listening even while paused.
    if (!_listening && event.kind != ListenEventKind.clap) {
      _addLog('${event.label} ignored — paused (clap to resume)');
      return;
    }
    _addLog(
      '${event.label} -> ${event.actionLabel} '
      '(${(event.confidence * 100).round()}%)',
    );
    switch (event.action) {
      case LisenAction.click:
        setState(() {
          if (_selected < 0) _selected = 0;
          _tapCounts[_selected] = (_tapCounts[_selected] ?? 0) + 1;
          _flashIndex = _selected;
        });
        Future.delayed(const Duration(milliseconds: 250), () {
          if (mounted) setState(() => _flashIndex = -1);
        });
        break;
      case LisenAction.open:
        setState(() {
          if (_selected < 0) _selected = 0;
          _opened = _selected;
        });
        break;
      case LisenAction.scroll:
        setState(() {
          _selected = (_selected < 0 ? 0 : _selected) +
              (event.scrollDown ? 1 : -1);
          _selected = _selected.clamp(0, _items.length - 1);
        });
        _scrollController.animateTo(
          _selected * 72.0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
        break;
      case LisenAction.toggleListening:
        setState(() => _listening = !_listening);
        break;
      case LisenAction.reset:
        setState(() {
          _selected = -1;
          _opened = -1;
        });
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
        break;
    }
  }

  void _addLog(String line) {
    setState(() {
      _log.insert(0, line);
      if (_log.length > 20) _log.removeLast();
    });
  }

  Future<void> _switchMode(SourceMode mode) async {
    if (mode == _mode) return;
    if (mode == SourceMode.live) {
      try {
        await _live.start();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _status = 'Live sensors unavailable: $e — staying on simulator.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_status)),
        );
        return;
      }
      _sim.stop();
      _listenTo(_live.stream);
      setState(() {
        _mode = SourceMode.live;
        _status = 'Live: microphone + accelerometer. Put the phone on the desk.';
      });
    } else {
      await _live.stop();
      _sim.start();
      _listenTo(_sim.stream);
      setState(() {
        _mode = SourceMode.simulator;
        _status = 'Simulator: virtual desk. Tap a gesture below.';
      });
    }
  }

  void _updateTuning(Tuning tuning) {
    setState(() {
      _tuning = tuning;
      _detector.tuning = tuning;
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _sim.dispose();
    _live.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sample = _lastSample;
    final dev = sample == null ? 0.0 : (sample.magnitude - 9.81).abs();
    final db = sample?.db ?? -60.0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lisen — it listens'),
        actions: [
          IconButton(
            key: const Key('listening-toggle'),
            tooltip: _listening ? 'Pause listening' : 'Resume listening',
            icon: Icon(_listening ? Icons.hearing : Icons.hearing_disabled),
            onPressed: () => setState(() => _listening = !_listening),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _StatusCard(
            listening: _listening,
            mode: _mode,
            status: _status,
            onModeChanged: _switchMode,
          ),
          const SizedBox(height: 12),
          _Meters(vibration: dev, db: db),
          const SizedBox(height: 12),
          _GestureButtons(
            onTap: _sim.tap,
            onDoubleTap: _sim.doubleTap,
            onKnock: _sim.knock,
            onClap: _sim.clap,
            onScrollDown: _sim.scrollDown,
            onScrollUp: _sim.scrollUp,
            onShake: _sim.shake,
            onNoise: _sim.backgroundNoise,
            onDemo: _playDemo,
            enabled: _mode == SourceMode.simulator,
          ),
          const SizedBox(height: 12),
          _TuningPanel(tuning: _tuning, onChanged: _updateTuning),
          const SizedBox(height: 12),
          const Text(
            'Your list — tap the desk to click, rub to scroll',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 300,
            child: ListView.builder(
              controller: _scrollController,
              itemCount: _items.length,
              itemBuilder: (context, i) {
                final taps = _tapCounts[i] ?? 0;
                final selected = i == _selected;
                final opened = i == _opened;
                final flashing = i == _flashIndex;
                return Card(
                  color: flashing
                      ? Colors.teal.shade100
                      : selected
                          ? Colors.teal.shade50
                          : null,
                  child: ListTile(
                    leading: Icon(
                      opened
                          ? Icons.check_circle
                          : taps > 0
                              ? Icons.touch_app
                              : Icons.circle_outlined,
                      color: opened ? Colors.teal : null,
                    ),
                    title: Text(_items[i]),
                    subtitle: opened
                        ? const Text('Opened — double tap did this')
                        : taps > 0
                            ? Text('Tapped $taps×')
                            : selected
                                ? const Text('Focused — tap to click')
                                : null,
                    onTap: () => setState(() => _selected = i),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Heard — event log',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          if (_log.isEmpty)
            const Text('Nothing yet. Try a tap, a scroll, or a clap.')
          else
            ..._log.map((line) => Text('• $line')),
          const SizedBox(height: 12),
          const Text(
            'How it maps\n'
            'Tap desk -> click focused item · Double tap -> open it · '
            'Rub desk up/down -> scroll · Clap -> pause / resume listening · '
            'Shake -> clear & go to top.\n'
            'On a real phone the same detector reads the microphone '
            '(record) and accelerometer (sensors_plus). In this virtual '
            'environment the simulator plays the same signals.',
            style: TextStyle(color: Colors.black54),
          ),
        ],
      ),
    );
  }

  void _playDemo() {
    _sim.tap();
    Future.delayed(const Duration(milliseconds: 600), _sim.scrollDown);
    Future.delayed(const Duration(milliseconds: 1600), _sim.doubleTap);
    Future.delayed(const Duration(milliseconds: 2600), _sim.clap);
    Future.delayed(const Duration(milliseconds: 3400), _sim.clap);
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.listening,
    required this.mode,
    required this.status,
    required this.onModeChanged,
  });

  final bool listening;
  final SourceMode mode;
  final String status;
  final ValueChanged<SourceMode> onModeChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  listening ? Icons.graphic_eq : Icons.pause_circle,
                  color: listening ? Colors.teal : Colors.grey,
                ),
                const SizedBox(width: 8),
                Text(
                  listening ? 'Listening' : 'Paused',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SegmentedButton<SourceMode>(
              segments: const [
                ButtonSegment(
                  value: SourceMode.simulator,
                  label: Text('Simulator'),
                ),
                ButtonSegment(
                  value: SourceMode.live,
                  label: Text('Live phone'),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (s) => onModeChanged(s.first),
            ),
            const SizedBox(height: 6),
            Text(status),
          ],
        ),
      ),
    );
  }
}

class _Meters extends StatelessWidget {
  const _Meters({required this.vibration, required this.db});

  final double vibration;
  final double db;

  @override
  Widget build(BuildContext context) {
    final vibFrac = (vibration / 10).clamp(0.0, 1.0);
    final dbFrac = ((db + 60) / 60).clamp(0.0, 1.0);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Vibration  ${vibration.toStringAsFixed(2)} m/s² above rest'),
            LinearProgressIndicator(value: vibFrac),
            const SizedBox(height: 8),
            Text('Sound  ${db.toStringAsFixed(0)} dBFS'),
            LinearProgressIndicator(value: dbFrac),
          ],
        ),
      ),
    );
  }
}

class _GestureButtons extends StatelessWidget {
  const _GestureButtons({
    required this.onTap,
    required this.onDoubleTap,
    required this.onKnock,
    required this.onClap,
    required this.onScrollDown,
    required this.onScrollUp,
    required this.onShake,
    required this.onNoise,
    required this.onDemo,
    required this.enabled,
  });

  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final VoidCallback onKnock;
  final VoidCallback onClap;
  final VoidCallback onScrollDown;
  final VoidCallback onScrollUp;
  final VoidCallback onShake;
  final VoidCallback onNoise;
  final VoidCallback onDemo;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    Widget button(String label, VoidCallback onPressed, {Key? key}) {
      return ElevatedButton(
        key: key,
        onPressed: enabled ? onPressed : null,
        child: Text(label),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Virtual desk — play a gesture',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                button('Tap', onTap, key: const Key('sim-tap')),
                button('Double tap', onDoubleTap,
                    key: const Key('sim-double-tap')),
                button('Knock', onKnock, key: const Key('sim-knock')),
                button('Scroll up', onScrollUp,
                    key: const Key('sim-scroll-up')),
                button('Scroll down', onScrollDown,
                    key: const Key('sim-scroll-down')),
                button('Clap', onClap, key: const Key('sim-clap')),
                button('Shake', onShake, key: const Key('sim-shake')),
                button('Room noise', onNoise, key: const Key('sim-noise')),
                button('Play demo', onDemo, key: const Key('sim-demo')),
              ],
            ),
            if (!enabled)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Switch back to Simulator to play gestures.',
                  style: TextStyle(color: Colors.black54),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TuningPanel extends StatelessWidget {
  const _TuningPanel({required this.tuning, required this.onChanged});

  final Tuning tuning;
  final ValueChanged<Tuning> onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Tuning',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => onChanged(Tuning.defaults),
                  child: const Text('Reset defaults'),
                ),
              ],
            ),
            _SliderRow(
              label: 'Sensitivity',
              value: tuning.sensitivity,
              min: 0.2,
              max: 1.0,
              display: tuning.sensitivity.toStringAsFixed(2),
              onChanged: (v) =>
                  onChanged(tuning.copyWith(sensitivity: v)),
            ),
            _SliderRow(
              label: 'Tap threshold',
              value: tuning.tapAccelThreshold,
              min: 1.5,
              max: 6.0,
              display: '${tuning.tapAccelThreshold.toStringAsFixed(1)} m/s²',
              onChanged: (v) =>
                  onChanged(tuning.copyWith(tapAccelThreshold: v)),
            ),
            _SliderRow(
              label: 'Double-tap window',
              value: tuning.doubleTapWindow.inMilliseconds.toDouble(),
              min: 200,
              max: 600,
              display: '${tuning.doubleTapWindow.inMilliseconds} ms',
              onChanged: (v) => onChanged(tuning.copyWith(
                  doubleTapWindow: Duration(milliseconds: v.round()))),
            ),
            Text(
              'Effective tap threshold now: '
              '${tuning.effectiveTapThreshold.toStringAsFixed(2)} m/s²',
              style: const TextStyle(color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String display;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 130, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
        SizedBox(width: 70, child: Text(display, textAlign: TextAlign.right)),
      ],
    );
  }
}
