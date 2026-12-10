import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Offset;

/// Landmarks sent by web/facemesh.js and the Android MainActivity, in this
/// order (x, y pairs, normalized to the camera image).
const List<int> kGazeLandmarks = [
  33,
  133,
  159,
  145,
  468, // right eye: image-left corner, image-right corner, top lid, bottom lid, iris
  362,
  263,
  386,
  374,
  473, // left eye: image-left corner, image-right corner, top lid, bottom lid, iris
  1,
  10,
  152,
  234,
  454, // nose tip, forehead, chin, face edge (image-left), face edge (image-right)
  160, 144, 158, 153, // right eye lids (for eye-aspect-ratio)
  385, 380, 387, 373, // left eye lids (for eye-aspect-ratio)
];

/// Blendshape scores sent with each frame, in this order.
const List<String> kGazeBlendshapes = [
  'eyeBlinkLeft',
  'eyeBlinkRight',
  'eyeLookDownLeft',
  'eyeLookDownRight',
  'eyeLookInLeft',
  'eyeLookInRight',
  'eyeLookOutLeft',
  'eyeLookOutRight',
  'eyeLookUpLeft',
  'eyeLookUpRight',
];

/// One camera frame turned into gaze features.
class GazeFrame {
  GazeFrame._({
    required this.face,
    required this.timeMs,
    this.features = const [],
    this.blinkScore = 0,
    this.ear = 0,
    this.hasBlendshapes = false,
    this.faceCenter = const Offset(0.5, 0.5),
    this.faceSize = 0,
  });

  final bool face;
  final double timeMs;

  /// Eye-in-head and head-pose features used by [GazeModel].
  final List<double> features;

  /// 0 (open) .. 1 (closed), from blendshapes when available.
  final double blinkScore;

  /// Eye aspect ratio (fallback blink signal).
  final double ear;
  final bool hasBlendshapes;

  /// Face position in a mirror view (0..1), for "move into view" guidance.
  final Offset faceCenter;

  /// Face width as a fraction of the camera image width.
  final double faceSize;

  static const int featureCount = 7;

  static GazeFrame noFace(double timeMs) =>
      GazeFrame._(face: false, timeMs: timeMs);

  /// Parses the JSON sent by the platform code. Returns null if unusable.
  static GazeFrame? parse(String data, double nowMs) {
    final Object? decoded;
    try {
      decoded = jsonDecode(data);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final t = (decoded['t'] as num?)?.toDouble() ?? nowMs;
    if (decoded['f'] != 1) return GazeFrame.noFace(t);
    final rawP = decoded['p'];
    if (rawP is! List || rawP.length < kGazeLandmarks.length * 2) return null;
    final aspect = ((decoded['a'] as num?)?.toDouble() ?? (4 / 3)).clamp(
      0.3,
      3.0,
    );
    final pts = List<Offset>.generate(
      kGazeLandmarks.length,
      (i) => Offset(
        (rawP[i * 2] as num).toDouble() * aspect,
        (rawP[i * 2 + 1] as num).toDouble(),
      ),
    );
    final rawB = decoded['b'];
    List<double>? bs;
    if (rawB is List && rawB.length >= kGazeBlendshapes.length) {
      bs = rawB.map((e) => (e as num).toDouble()).toList();
    }
    return _build(pts, bs, aspect, t);
  }

  static GazeFrame? _build(
    List<Offset> p,
    List<double>? bs,
    double aspect,
    double t,
  ) {
    Offset at(int landmark) => p[kGazeLandmarks.indexOf(landmark)];

    final right = _EyeGeom(at(33), at(133), at(159), at(145), at(468));
    final left = _EyeGeom(at(362), at(263), at(386), at(374), at(473));
    if (right.width <= 1e-6 || left.width <= 1e-6) return null;

    final h = (right.h + left.h) / 2;
    final v = (right.v + left.v) / 2;
    final ap = (right.aperture + left.aperture) / 2;

    double bsH = 0, bsV = 0, blink = 0;
    if (bs != null) {
      // Positive bsH: looking toward the person's left. Positive bsV: looking up.
      bsH = ((bs[6] - bs[4]) - (bs[7] - bs[5])) / 2;
      bsV = ((bs[8] + bs[9]) - (bs[2] + bs[3])) / 2;
      blink = (bs[0] + bs[1]) / 2;
    }

    final faceL = at(234), faceR = at(454);
    final faceVec = faceR - faceL;
    final faceW = faceVec.distance;
    if (faceW <= 1e-6) return null;
    final uFace = faceVec / faceW;
    final nFace = Offset(-uFace.dy, uFace.dx);
    final faceMid = (faceL + faceR) / 2;
    final nose = at(1);
    final eyeMid = (right.mid + left.mid) / 2;
    final faceH = (at(10) - at(152)).distance;
    final yaw = _dot(nose - faceMid, uFace) / faceW;
    final pitch = faceH <= 1e-6 ? 0.0 : _dot(nose - eyeMid, nFace) / faceH;

    double earOf(int p1, int p2, int p3, int p4, int p5, int p6) {
      final w = (at(p1) - at(p4)).distance;
      if (w <= 1e-6) return 0;
      return ((at(p2) - at(p6)).distance + (at(p3) - at(p5)).distance) /
          (2 * w);
    }

    final ear =
        (earOf(33, 160, 158, 133, 153, 144) +
            earOf(362, 385, 387, 263, 373, 380)) /
        2;

    return GazeFrame._(
      face: true,
      timeMs: t,
      features: [h, v, ap, bsH, bsV, yaw, pitch],
      blinkScore: blink,
      ear: ear,
      hasBlendshapes: bs != null,
      // Mirror horizontally so it matches what a selfie view shows.
      faceCenter: Offset(1 - faceMid.dx / aspect, faceMid.dy),
      faceSize: faceW / aspect,
    );
  }
}

double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

/// Iris position inside one eye, measured along the line between the eye
/// corners, so it reflects eye rotation rather than head position.
class _EyeGeom {
  _EyeGeom(Offset a, Offset b, Offset top, Offset bottom, Offset iris) {
    final axis = b - a;
    width = axis.distance;
    mid = (a + b) / 2;
    if (width <= 1e-6) return;
    final u = axis / width;
    final n = Offset(-u.dy, u.dx); // points down the face
    h = _dot(iris - mid, u) / width;
    v = _dot(iris - mid, n) / width;
    aperture = _dot(bottom - top, n) / width;
  }

  double width = 0;
  Offset mid = Offset.zero;
  double h = 0;
  double v = 0;
  double aperture = 0;
}

/// Per-person mapping from gaze features to a screen position (0..1),
/// learned with ridge regression from the calibration samples.
class GazeModel {
  GazeModel._(
    this._mean,
    this._std,
    this._wx,
    this._wy,
    this.quality,
    this.error,
  );

  final List<double> _mean;
  final List<double> _std;
  final List<double> _wx;
  final List<double> _wy;

  /// 'good', 'fair' or 'poor'.
  final String quality;

  /// Average cross-validated error as a fraction of the screen size.
  final double error;

  Offset predict(List<double> f) {
    double x = _wx[0], y = _wy[0];
    for (var i = 0; i < _mean.length; i++) {
      final z = (f[i] - _mean[i]) / _std[i];
      x += _wx[i + 1] * z;
      y += _wy[i + 1] * z;
    }
    return Offset(x, y);
  }

  /// Fits a model. [samples] are (features, screen target) pairs; samples with
  /// the same target belong to one calibration point.
  static GazeModel? fit(List<GazeSample> samples) {
    final clean = _removeOutliers(samples);
    if (clean.length < 20) return null;
    final targets = <Offset>{for (final s in clean) s.target}.toList();
    if (targets.length < 5) return null;

    final dim = clean.first.features.length;
    final mean = List<double>.filled(dim, 0);
    final std = List<double>.filled(dim, 0);
    for (final s in clean) {
      for (var i = 0; i < dim; i++) {
        mean[i] += s.features[i];
      }
    }
    for (var i = 0; i < dim; i++) {
      mean[i] /= clean.length;
    }
    for (final s in clean) {
      for (var i = 0; i < dim; i++) {
        final d = s.features[i] - mean[i];
        std[i] += d * d;
      }
    }
    for (var i = 0; i < dim; i++) {
      std[i] = math.sqrt(std[i] / clean.length);
      if (std[i] < 1e-6) std[i] = 1e9; // constant feature: ignore it
    }

    List<double> row(GazeSample s) => [
      1.0,
      for (var i = 0; i < dim; i++) (s.features[i] - mean[i]) / std[i],
    ];

    // Pick the regularization strength by leaving one calibration point out.
    const lambdas = [0.3, 1.0, 3.0, 10.0, 30.0];
    var bestLambda = lambdas[1];
    var bestErr = double.infinity;
    for (final lambda in lambdas) {
      var errSum = 0.0;
      var count = 0;
      for (final held in targets) {
        final train = clean.where((s) => s.target != held).toList();
        final test = clean.where((s) => s.target == held).toList();
        final wx = _ridge(
          train.map(row).toList(),
          train.map((s) => s.target.dx).toList(),
          lambda,
        );
        final wy = _ridge(
          train.map(row).toList(),
          train.map((s) => s.target.dy).toList(),
          lambda,
        );
        if (wx == null || wy == null) continue;
        // Error of the averaged prediction for the held-out point.
        var px = 0.0, py = 0.0;
        for (final s in test) {
          final r = row(s);
          for (var i = 0; i < r.length; i++) {
            px += wx[i] * r[i];
            py += wy[i] * r[i];
          }
        }
        px /= test.length;
        py /= test.length;
        errSum += (Offset(px, py) - held).distance;
        count++;
      }
      final err = count == 0 ? double.infinity : errSum / count;
      if (err < bestErr) {
        bestErr = err;
        bestLambda = lambda;
      }
    }

    final rows = clean.map(row).toList();
    final wx = _ridge(rows, clean.map((s) => s.target.dx).toList(), bestLambda);
    final wy = _ridge(rows, clean.map((s) => s.target.dy).toList(), bestLambda);
    if (wx == null || wy == null) return null;
    final quality = bestErr < 0.12
        ? 'good'
        : bestErr < 0.2
        ? 'fair'
        : 'poor';
    return GazeModel._(
      mean,
      std,
      wx,
      wy,
      quality,
      bestErr.isFinite ? bestErr : 1,
    );
  }

  static List<GazeSample> _removeOutliers(List<GazeSample> samples) {
    final byTarget = <Offset, List<GazeSample>>{};
    for (final s in samples) {
      byTarget.putIfAbsent(s.target, () => []).add(s);
    }
    final kept = <GazeSample>[];
    for (final group in byTarget.values) {
      if (group.length < 4) {
        kept.addAll(group);
        continue;
      }
      final dim = group.first.features.length;
      final med = List<double>.generate(
        dim,
        (i) => _median(group.map((s) => s.features[i]).toList()),
      );
      final mad = List<double>.generate(
        dim,
        (i) => math.max(
          _median(group.map((s) => (s.features[i] - med[i]).abs()).toList()),
          1e-6,
        ),
      );
      for (final s in group) {
        var ok = true;
        for (var i = 0; i < dim; i++) {
          if ((s.features[i] - med[i]).abs() / mad[i] > 3.5) {
            ok = false;
            break;
          }
        }
        if (ok) kept.add(s);
      }
    }
    return kept;
  }

  static double _median(List<double> v) {
    v.sort();
    final n = v.length;
    if (n == 0) return 0;
    return n.isOdd ? v[n ~/ 2] : (v[n ~/ 2 - 1] + v[n ~/ 2]) / 2;
  }

  /// Solves (XᵀX + λI')w = Xᵀy, where the intercept is not penalized.
  static List<double>? _ridge(
    List<List<double>> x,
    List<double> y,
    double lambda,
  ) {
    if (x.isEmpty) return null;
    final n = x.first.length;
    final a = List.generate(n, (_) => List<double>.filled(n + 1, 0));
    for (var r = 0; r < x.length; r++) {
      final row = x[r];
      for (var i = 0; i < n; i++) {
        for (var j = 0; j < n; j++) {
          a[i][j] += row[i] * row[j];
        }
        a[i][n] += row[i] * y[r];
      }
    }
    for (var i = 1; i < n; i++) {
      a[i][i] += lambda;
    }
    // Gaussian elimination with partial pivoting.
    for (var col = 0; col < n; col++) {
      var pivot = col;
      for (var r = col + 1; r < n; r++) {
        if (a[r][col].abs() > a[pivot][col].abs()) pivot = r;
      }
      if (a[pivot][col].abs() < 1e-12) return null;
      final tmp = a[col];
      a[col] = a[pivot];
      a[pivot] = tmp;
      for (var r = 0; r < n; r++) {
        if (r == col) continue;
        final f = a[r][col] / a[col][col];
        if (f == 0) continue;
        for (var c = col; c <= n; c++) {
          a[r][c] -= f * a[col][c];
        }
      }
    }
    return List<double>.generate(n, (i) => a[i][n] / a[i][i]);
  }

  Map<String, Object> toJson() => {
    'v': 1,
    'mean': _mean,
    'std': _std,
    'wx': _wx,
    'wy': _wy,
    'quality': quality,
    'error': error,
  };

  static GazeModel? fromJson(Object? json) {
    if (json is! Map || json['v'] != 1) return null;
    try {
      List<double> list(String k) =>
          (json[k] as List).map((e) => (e as num).toDouble()).toList();
      final mean = list('mean');
      if (mean.length != GazeFrame.featureCount) return null;
      return GazeModel._(
        mean,
        list('std'),
        list('wx'),
        list('wy'),
        json['quality'] as String? ?? 'fair',
        (json['error'] as num?)?.toDouble() ?? 0.15,
      );
    } catch (_) {
      return null;
    }
  }
}

class GazeSample {
  const GazeSample(this.features, this.target);
  final List<double> features;
  final Offset target;
}

/// One-Euro filter: smooth when the gaze rests, responsive when it jumps.
class OneEuroFilter2D {
  OneEuroFilter2D({this.minCutoff = 1.0, this.beta = 2.0, this.dCutoff = 1.0});

  final double minCutoff;
  final double beta;
  final double dCutoff;

  Offset? _x;
  Offset _dx = Offset.zero;
  double? _t;

  static double _alpha(double cutoff, double dt) {
    final tau = 1 / (2 * math.pi * cutoff);
    return 1 / (1 + tau / dt);
  }

  Offset filter(Offset value, double timeMs) {
    final prev = _x;
    final prevT = _t;
    _t = timeMs;
    if (prev == null || prevT == null) {
      _x = value;
      return value;
    }
    final dt = ((timeMs - prevT) / 1000).clamp(1 / 120, 0.5);
    final rawD = (value - prev) / dt;
    final ad = _alpha(dCutoff, dt);
    _dx = _dx + (rawD - _dx) * ad;
    final cutoff = minCutoff + beta * _dx.distance;
    final a = _alpha(cutoff, dt);
    final next = prev + (value - prev) * a;
    _x = next;
    return next;
  }

  void reset([Offset? to]) {
    _x = to;
    _dx = Offset.zero;
    _t = null;
  }
}

enum EyeGesture { select, back, emergency }

/// Turns the eye-closed signal into deliberate gestures, so that ordinary
/// blinking never clicks anything:
/// * close both eyes for about half a second → select
/// * two quick blinks → back
/// * three quick blinks → emergency
class BlinkGestureDetector {
  bool _closed = false;
  double _closedAt = 0;
  double _openedAt = -1e9;
  final List<double> _quick = [];
  double _openBaseline = 0.08;
  double _earBaseline = 0.3;

  static const double longMinMs = 380;
  static const double longMaxMs = 2200;
  static const double quickMinMs = 50;
  static const double quickGapMs = 700;

  bool get eyesClosed => _closed;

  /// How long the eyes have been closed (0 when open).
  double closedFor(double nowMs) => _closed ? nowMs - _closedAt : 0;

  /// True shortly after the eyes reopened (gaze is unreliable then).
  bool settling(double nowMs) => nowMs - _openedAt < 140;

  EyeGesture? update(GazeFrame f) {
    final now = f.timeMs;
    bool closedNow;
    bool openNow;
    if (f.hasBlendshapes) {
      final closeT = math.max(0.45, _openBaseline + 0.32);
      final openT = math.max(0.28, _openBaseline + 0.16);
      closedNow = f.blinkScore >= closeT;
      openNow = f.blinkScore <= openT;
      if (!_closed && openNow) {
        _openBaseline += (f.blinkScore - _openBaseline) * 0.02;
      }
    } else {
      closedNow = f.ear < _earBaseline * 0.62;
      openNow = f.ear > _earBaseline * 0.8;
      if (!_closed && openNow) _earBaseline += (f.ear - _earBaseline) * 0.02;
    }

    EyeGesture? gesture;
    if (!_closed && closedNow) {
      _closed = true;
      _closedAt = now;
    } else if (_closed && openNow) {
      _closed = false;
      _openedAt = now;
      final dur = now - _closedAt;
      if (dur >= longMinMs && dur <= longMaxMs) {
        _quick.clear();
        gesture = EyeGesture.select;
      } else if (dur >= quickMinMs && dur < longMinMs) {
        _quick.add(now);
      }
    }

    if (_quick.isNotEmpty && !_closed && now - _quick.last > quickGapMs) {
      final count = _quick.length;
      _quick.clear();
      if (count >= 3) {
        gesture = EyeGesture.emergency;
      } else if (count == 2) {
        gesture = EyeGesture.back;
      }
    }
    return gesture;
  }

  void reset() {
    _closed = false;
    _quick.clear();
  }
}
