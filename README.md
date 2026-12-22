# Lisen

**Lisen listens.** Put the phone on a desk and it hears and feels what's
around it — taps, knocks, claps, and the rub of a hand on the desk — and
turns them into actions in the app: clicks, opens, scrolls.

## How it maps

| You do | Lisen hears / feels | App does |
| --- | --- | --- |
| Tap the desk once | Short vibration + sound spike | Click the focused item |
| Tap twice, quickly | Two spikes within ~380 ms | Open the focused item |
| Knock harder | Bigger spike | Click (same as tap) |
| Rub the desk up / down | Sustained moderate vibration | Scroll + move focus |
| Clap | Loud sound, almost no vibration | Pause / resume listening |
| Shake the phone | Sustained hard vibration | Clear selection, back to top |
| Room noise | Below every threshold | Nothing (ignored) |

## How it works

One pipeline, two sources — the detector cannot tell them apart:

- `lib/src/detector.dart` — pure-Dart classifier. Tracks the resting
  acceleration baseline, spots short spikes (tap/clap), sustained rubs
  (scroll, direction estimated from the dominant axis) and shakes, with a
  cooldown and a double-tap window. No Flutter, no plugins, fully
  unit-tested.
- `lib/src/simulator.dart` — a virtual desk. Emits 50 Hz sensor samples
  (quiet baseline + scripted gestures) so the whole app can be driven and
  tested with no phone, mic, or accelerometer.
- `lib/src/live_source.dart` — the real phone source: accelerometer from
  `sensors_plus`, microphone level from `record` (stream mode, PCM
  discarded, only the dBFS level is used). Needs microphone permission
  (declared in `AndroidManifest.xml` / `Info.plist`); if live sensors are
  unavailable the app falls back to the simulator and says so.
- `lib/src/models.dart` — `SensorSample`, `ListenEvent`, `Tuning`.
- `lib/main.dart` — the UI: live vibration/sound meters, gesture buttons
  (simulator), tuning sliders, a list that actually reacts, event log.

## Tuning

In the app, under **Tuning**: sensitivity (0.2–1.0, scales the tap
threshold), tap threshold (m/s²), double-tap window (ms). Defaults:
sensitivity 0.6, tap threshold 3.5 m/s² (effective 3.22), double-tap
380 ms, scroll RMS 1.2 m/s² for 250 ms, shake RMS 3.0 m/s². Reset to
defaults any time. Tune it on your real desk — wood, glass and a soft
mat transmit taps very differently.

## Test it (virtual environment)

No Android SDK, Chrome, or Linux toolchain in this VM, so the virtual
test is:

```sh
export PATH="$HOME/flutter-sdk/bin:$PATH"
flutter analyze        # 0 issues
flutter test           # 19/19: detector, simulator end-to-end, widget
flutter build web --release --no-web-resources-cdn
python3 web_smoke_test.py   # headless Chromium: tap, scroll, clap
```

`--no-web-resources-cdn` matters here: the default build fetches CanvasKit
from gstatic, which is blocked in this sandbox and renders blank. The flag
bundles CanvasKit locally. `web_smoke_test.py` serves `build/web`,
clicks the simulator buttons in headless Chromium and screenshots each
step into `screenshots/` — verified 2026-12-22: Tap -> click (93%),
Scroll down -> scroll (61%), Clap -> toggle listening (100%), focus moved
and listening paused. Screenshots: `screenshots/01-loaded.png` …
`05-event-log.png`.

Known limits: scroll direction is an estimate from the dominant
accelerometer axis while rubbing; on a real phone, verify it with the
phone lying flat on the desk. Live mode is untested on a physical phone
(no device here) — mic + accelerometer permissions are declared, but the
first real-phone run should be a tuning session, not a demo.

## Run it

```sh
export PATH="$HOME/flutter-sdk/bin:$PATH"
flutter run            # on a connected phone, or
flutter run -d chrome  # web, where Chrome exists
```

Flutter 3.47.6 / Dart 3.13.5. Package `lisen`, org `com.geltrax.lisen`.
Not published to pub.dev.
