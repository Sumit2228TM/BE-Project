import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuro_link/eye_tracking/gaze_engine.dart';

/// Builds a frame payload the way web/facemesh.js does, for a face looking
/// at screen point [gaze] (0..1), with optional eyes-closed blink score.
String _payload(
  Offset gaze, {
  double blink = 0.02,
  double t = 0,
  Random? noise,
}) {
  final rnd = noise ?? Random(1);
  double n() => (rnd.nextDouble() - 0.5) * 0.0015;
  // Iris shifts inside the eye with gaze; the rest of the face stays put.
  final irisDx = (gaze.dx - 0.5) * 0.02;
  final irisDy = (gaze.dy - 0.5) * 0.008;
  final pts = <int, Offset>{
    33: const Offset(0.40, 0.45),
    133: const Offset(0.46, 0.45),
    159: const Offset(0.43, 0.44),
    145: const Offset(0.43, 0.46),
    468: Offset(0.43 + irisDx + n(), 0.45 + irisDy + n()),
    362: const Offset(0.54, 0.45),
    263: const Offset(0.60, 0.45),
    386: const Offset(0.57, 0.44),
    374: const Offset(0.57, 0.46),
    473: Offset(0.57 + irisDx + n(), 0.45 + irisDy + n()),
    1: const Offset(0.5, 0.52),
    10: const Offset(0.5, 0.32),
    152: const Offset(0.5, 0.7),
    234: const Offset(0.36, 0.5),
    454: const Offset(0.64, 0.5),
    160: const Offset(0.42, 0.44),
    144: const Offset(0.42, 0.46),
    158: const Offset(0.44, 0.44),
    153: const Offset(0.44, 0.46),
    385: const Offset(0.56, 0.44),
    380: const Offset(0.56, 0.46),
    387: const Offset(0.58, 0.44),
    373: const Offset(0.58, 0.46),
  };
  final p = <double>[];
  for (final i in kGazeLandmarks) {
    p
      ..add(pts[i]!.dx)
      ..add(pts[i]!.dy);
  }
  final lookLeft = (0.5 - gaze.dx).clamp(0.0, 1.0);
  final lookRight = (gaze.dx - 0.5).clamp(0.0, 1.0);
  final up = (0.5 - gaze.dy).clamp(0.0, 1.0);
  final down = (gaze.dy - 0.5).clamp(0.0, 1.0);
  final b = [
    blink,
    blink,
    down,
    down,
    lookRight,
    lookLeft,
    lookLeft,
    lookRight,
    up,
    up,
  ];
  return '{"f":1,"t":$t,"a":1.333,"p":[${p.join(',')}],"b":[${b.join(',')}]}';
}

void main() {
  test(
    'calibration model maps eye movement to the whole screen, corners included',
    () {
      final rnd = Random(7);
      const points = [
        Offset(0.5, 0.5),
        Offset(0.07, 0.08),
        Offset(0.5, 0.08),
        Offset(0.93, 0.08),
        Offset(0.93, 0.5),
        Offset(0.93, 0.92),
        Offset(0.5, 0.92),
        Offset(0.07, 0.92),
        Offset(0.07, 0.5),
        Offset(0.28, 0.29),
        Offset(0.72, 0.29),
        Offset(0.72, 0.71),
        Offset(0.28, 0.71),
      ];
      final samples = <GazeSample>[];
      for (final pt in points) {
        for (var i = 0; i < 25; i++) {
          final f = GazeFrame.parse(_payload(pt, noise: rnd), 0)!;
          samples.add(GazeSample(f.features, pt));
        }
      }
      final model = GazeModel.fit(samples);
      expect(model, isNotNull);
      expect(model!.quality, 'good');

      for (final probe in const [
        Offset(0.05, 0.05),
        Offset(0.95, 0.95),
        Offset(0.6, 0.4),
      ]) {
        final f = GazeFrame.parse(_payload(probe, noise: rnd), 0)!;
        final p = model.predict(f.features);
        expect(
          (p - probe).distance,
          lessThan(0.08),
          reason: 'probe $probe predicted $p',
        );
      }

      final restored = GazeModel.fromJson(model.toJson());
      expect(restored, isNotNull);
      final f = GazeFrame.parse(_payload(const Offset(0.3, 0.8)), 0)!;
      expect(
        (restored!.predict(f.features) - model.predict(f.features)).distance,
        lessThan(1e-9),
      );
    },
  );

  test('no-face frames are recognised', () {
    final f = GazeFrame.parse('{"f":0,"t":5}', 0);
    expect(f, isNotNull);
    expect(f!.face, isFalse);
  });

  group('blink gestures', () {
    EyeGesture? run(
      BlinkGestureDetector d,
      List<(double, double)> spans, {
      double tail = 1000,
    }) {
      // spans: (closed duration ms, open duration ms after it)
      EyeGesture? last;
      var t = 0.0;
      void frames(double until, double blink) {
        for (; t < until; t += 33) {
          last =
              d.update(
                GazeFrame.parse(
                  _payload(const Offset(0.5, 0.5), blink: blink, t: t),
                  t,
                )!,
              ) ??
              last;
        }
      }

      frames(500, 0.03);
      for (final (closed, open) in spans) {
        frames(t + closed, 0.9);
        frames(t + open, 0.03);
      }
      frames(t + tail, 0.03);
      return last;
    }

    test('a normal blink does nothing', () {
      expect(run(BlinkGestureDetector(), [(130, 0)]), isNull);
    });

    test('closing the eyes for half a second selects', () {
      expect(run(BlinkGestureDetector(), [(600, 0)]), EyeGesture.select);
    });

    test('two quick blinks go back', () {
      expect(
        run(BlinkGestureDetector(), [(130, 250), (130, 0)]),
        EyeGesture.back,
      );
    });

    test('three quick blinks trigger SOS', () {
      expect(
        run(BlinkGestureDetector(), [(130, 250), (130, 250), (130, 0)]),
        EyeGesture.emergency,
      );
    });

    test('resting the eyes for a long time does nothing', () {
      expect(run(BlinkGestureDetector(), [(4000, 0)]), isNull);
    });
  });
}
