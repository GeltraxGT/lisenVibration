import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lisen/main.dart';

/// The page is taller than the default 600px test viewport, so the list
/// and the event log live below the fold and are never built. Give the
/// test a tall viewport so everything is on screen at once.
Future<void> _pumpTall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const LisenApp());
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('Lisen boots in simulator mode, listening', (tester) async {
    await _pumpTall(tester);
    expect(find.text('Lisen — it listens'), findsOneWidget);
    expect(find.text('Listening'), findsOneWidget);
    expect(find.text('Simulator'), findsOneWidget);
  });

  testWidgets('simulated tap clicks the focused list item', (tester) async {
    await _pumpTall(tester);
    await tester.tap(find.byKey(const Key('sim-tap')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Tap -> click'), findsWidgets);
    expect(find.text('Tapped 1×'), findsOneWidget);
  });

  testWidgets('simulated scroll down moves focus and logs it', (tester) async {
    await _pumpTall(tester);
    await tester.tap(find.byKey(const Key('sim-scroll-down')));
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.textContaining('Scroll down -> scroll'), findsWidgets);
    expect(find.text('Focused — tap to click'), findsOneWidget);
  });

  testWidgets('simulated clap pauses listening, second clap resumes',
      (tester) async {
    await _pumpTall(tester);
    await tester.tap(find.byKey(const Key('sim-clap')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Paused'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sim-clap')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Listening'), findsOneWidget);
  });
}
