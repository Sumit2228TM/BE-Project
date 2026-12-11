import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../connect/connect_service.dart';
import '../eye_tracking/gaze_engine.dart';
import '../services/facemesh.dart';
import '../services/tts_service.dart';

enum _EyePage {
  calibration,
  dashboard,
  communicate,
  learn,
  games,
  smart,
  connect,
}

enum _CalibPhase { intro, running, done }

/// Something on screen that can be chosen by looking at it.
class _GazeTarget {
  _GazeTarget(this.key, this.label, this.onActivate, {this.repeat = false});
  final GlobalKey key;
  final String label;
  final VoidCallback onActivate;

  /// Keys on the keyboard may be chosen again by keeping the gaze on them.
  final bool repeat;
}

/// EyeUnlock: control the app with the eyes.
///
/// * Look at a button: it is highlighted and a ring fills around the pointer;
///   keep looking for about two seconds to select it.
/// * Or close both eyes for about half a second to select it straight away.
/// * Blink twice quickly to go back (from the dashboard: leave EyeUnlock),
///   three times for SOS.
/// Ordinary blinking never selects anything.
class EyeUnlockScreen extends StatefulWidget {
  const EyeUnlockScreen({super.key, this.openConnect = false});

  /// Open the Connect page as soon as tracking is ready (after calibration).
  final bool openConnect;

  @override
  State<EyeUnlockScreen> createState() => _EyeUnlockScreenState();
}

class _EyeUnlockScreenState extends State<EyeUnlockScreen>
    with SingleTickerProviderStateMixin {
  static const _bg = Color(0xFF0B1220);
  static const _panel = Color(0xFF111C30);
  static const _accent = Color(0xFF36C2FF);
  static const _border = Color(0xFF2A3D61);
  static const _focus = Color(0xFFFFD54F);
  static const _prefsModel = 'eyeunlock_gaze_model_v1';

  /// How long to keep looking at a button to select it. Two seconds, so a
  /// passing glance never triggers anything.
  static const double _dwellMs = 2000;

  static const List<String> _quickPhrases = [
    'I need water',
    'I am hungry',
    'Take me to washroom',
    'I need help',
    'Call doctor',
    'I am feeling pain',
    'Thank you',
    'Yes',
    'No',
  ];

  /// Calibration dots, as fractions of the screen. Starts in the middle, goes
  /// round the edges (so corners are reachable), then fills in the middle.
  static const List<Offset> _calibPoints = [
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

  late final AnimationController _pulse;
  late final TtsService _tts;
  final Stopwatch _clock = Stopwatch()..start();
  double get _now => _clock.elapsedMilliseconds.toDouble();

  _EyePage _page = _EyePage.calibration;
  bool _loadingSaved = true;

  // ---- tracking state ----
  final BlinkGestureDetector _blink = BlinkGestureDetector();
  final OneEuroFilter2D _filter = OneEuroFilter2D(minCutoff: 0.9, beta: 2.2);
  GazeModel? _model;
  Offset _bias = Offset.zero;
  bool _faceDetected = false;
  bool _cameraError = false;
  String _cameraStatus = 'Starting camera...';
  double _lastFaceAt = -1e9;
  Timer? _ticker;
  final ValueNotifier<Offset?> _cursor = ValueNotifier<Offset?>(null);
  final ValueNotifier<double> _dwell = ValueNotifier<double>(0);
  final ValueNotifier<(Offset, double)> _facePos =
      ValueNotifier<(Offset, double)>((const Offset(0.5, 0.5), 0));

  // ---- gaze targets ----
  final List<_GazeTarget> _targets = [];
  final List<GlobalKey> _keys = [];
  int? _focusIndex;
  int? _candidate;
  double _candidateSince = 0;
  int? _locked;
  double _dwellAccum = 0;
  double _lastDwellTick = 0;
  double _pageShownAt = 0;
  int? _flashIndex;

  // ---- calibration ----
  _CalibPhase _calibPhase = _CalibPhase.intro;
  int _calibIndex = 0;
  double _pointStart = 0;
  int _pointSamples = 0;
  final List<GazeSample> _calibSamples = [];
  final ValueNotifier<double> _calibElapsed = ValueNotifier<double>(0);
  double? _faceGoodSince;
  bool _autoStartEnabled = true;
  int? _autoStartIn;
  int? _autoContinueIn;
  String _calibResult = '';

  // ---- page content ----
  String _typedText = '';
  bool _lightOn = false;
  bool _fanOn = false;
  bool _sosArmed = false;
  int? _sosCountdown;
  Timer? _sosTimer;
  int _targetHits = 0;
  int _reactionHits = 0;
  bool _reactionReady = false;
  Offset _targetPos = const Offset(0.35, 0.55);
  Timer? _reactionTimer;
  bool _showDetails = false;

  // ---- connect (cross-mode chat) ----
  late final ConnectService _connect;
  StreamSubscription<ConnectMessage>? _connectSub;
  bool _pendingConnect = false;
  bool _composeForConnect = false;

  @override
  void initState() {
    super.initState();
    _tts = context.read<TtsService>();
    _connect = context.read<ConnectService>();
    _pendingConnect = widget.openConnect;
    _connectSub = _connect.incoming.listen(_onConnectIncoming);
    _connect.addListener(_onConnectChanged);
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _reactionTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || _page != _EyePage.games) return;
      setState(() => _reactionReady = !_reactionReady);
    });
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    unawaited(_loadSavedCalibration());
    unawaited(_initCamera());
  }

  @override
  void dispose() {
    _connectSub?.cancel();
    _connect.removeListener(_onConnectChanged);
    _reactionTimer?.cancel();
    _ticker?.cancel();
    _sosTimer?.cancel();
    stopFaceMeshNative();
    unawaited(_tts.stop());
    _pulse.dispose();
    _cursor.dispose();
    _dwell.dispose();
    _facePos.dispose();
    _calibElapsed.dispose();
    super.dispose();
  }

  // ===========================================================================
  // Camera and frames
  // ===========================================================================

  Future<void> _loadSavedCalibration() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsModel);
      final model = raw == null ? null : GazeModel.fromJson(jsonDecode(raw));
      if (!mounted) return;
      if (model != null) {
        _model = model;
        _goTo(_EyePage.dashboard);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _showHint(
              'Using your saved calibration. Look at the target icon at the top to calibrate again.',
            );
          }
        });
      }
    } catch (_) {
      // No saved calibration: start with calibration.
    }
    if (mounted) setState(() => _loadingSaved = false);
  }

  Future<void> _saveCalibration(GazeModel model) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsModel, jsonEncode(model.toJson()));
    } catch (_) {}
  }

  void _onCameraError(String message) {
    if (!mounted) return;
    setState(() {
      _cameraError = true;
      _cameraStatus = message;
      _faceDetected = false;
    });
    _cursor.value = null;
  }

  Future<void> _initCamera() async {
    if (!kIsWeb) {
      final permission = await Permission.camera.request();
      if (!permission.isGranted) {
        _onCameraError(
          'Camera permission is needed for eye tracking. You can still use touch.',
        );
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _cameraError = false;
      _cameraStatus = 'Starting camera… allow it if the browser asks.';
    });
    stopFaceMeshNative();
    startFaceMeshNative(_onFrame, onError: _onCameraError);
  }

  /// Runs a few times a second: face-lost detection and automatic steps.
  void _tick() {
    if (!mounted) return;
    final now = _now;
    if (_faceDetected && now - _lastFaceAt > 1200) {
      setState(() => _faceDetected = false);
      _cursor.value = null;
      _dwell.value = 0;
      _dwellAccum = 0;
      _faceGoodSince = null;
    }
    if (_page == _EyePage.calibration &&
        _calibPhase == _CalibPhase.intro &&
        _autoStartEnabled &&
        !_loadingSaved) {
      final since = _faceGoodSince;
      int? countdown;
      if (since != null && _sosCountdown == null) {
        final left = 4500 - (now - since);
        if (left <= 0) {
          _startCalibration();
          return;
        }
        if (left <= 3000) countdown = (left / 1000).ceil();
      }
      if (countdown != _autoStartIn) setState(() => _autoStartIn = countdown);
    }
  }

  void _onFrame(String data) {
    if (!mounted) return;
    final now = _now;
    final f = GazeFrame.parse(data, now);
    if (f == null) return;
    if (!f.face) {
      if (_page == _EyePage.calibration && _calibPhase == _CalibPhase.running) {
        // Wait at this dot until the face is back.
        _pointStart = now;
        _pointSamples = 0;
      }
      _faceGoodSince = null;
      return;
    }

    _lastFaceAt = now;
    if (!_faceDetected || _cameraError) {
      setState(() {
        _faceDetected = true;
        _cameraError = false;
        _cameraStatus = 'Tracking';
      });
    }
    _facePos.value = (f.faceCenter, f.faceSize);
    final good = _faceWellPlaced(f.faceCenter, f.faceSize);
    if (!good) {
      _faceGoodSince = null;
    } else {
      _faceGoodSince ??= now;
    }

    final gesture = _blink.update(f);
    final eyesOpen = !_blink.eyesClosed && !_blink.settling(f.timeMs);

    if (_page == _EyePage.calibration && _calibPhase == _CalibPhase.running) {
      _collectCalibrationSample(f, eyesOpen, now);
      return;
    }

    final model = _model;
    if (model == null) {
      // Without calibration the pointer would wander, so it stays hidden and
      // the main button (Start Calibration) is focused for a long blink.
      _cursor.value = null;
      _focusDefaultTarget();
      if (gesture != null) _onGesture(gesture, now);
      return;
    }
    if (eyesOpen) {
      final raw = model.predict(f.features);
      final smooth = _filter.filter(raw, f.timeMs);
      _cursor.value = Offset(
        (smooth.dx + _bias.dx).clamp(0.0, 1.0),
        (smooth.dy + _bias.dy).clamp(0.0, 1.0),
      );
    }
    _updateFocusAndDwell(now, eyesOpen);
    if (gesture != null) _onGesture(gesture, now);
  }

  static bool _faceWellPlaced(Offset c, double size) =>
      (c.dx - 0.5).abs() < 0.2 &&
      (c.dy - 0.5).abs() < 0.22 &&
      size > 0.16 &&
      size < 0.7;

  // ===========================================================================
  // Focus, dwell and gestures
  // ===========================================================================

  void _updateFocusAndDwell(double now, bool eyesOpen) {
    final cursor = _cursor.value;
    final dt = _lastDwellTick == 0
        ? 0.0
        : (now - _lastDwellTick).clamp(0.0, 120.0);
    _lastDwellTick = now;
    if (cursor == null || !_gazeSelectionEnabled) {
      _dwell.value = 0;
      return;
    }
    final size = MediaQuery.sizeOf(context);
    final px = Offset(cursor.dx * size.width, cursor.dy * size.height);
    final hit = _hitTest(px);

    // Small delay before moving the highlight so jitter does not flicker it.
    if (hit != _focusIndex) {
      if (hit != _candidate) {
        _candidate = hit;
        _candidateSince = now;
      } else if (now - _candidateSince >= 130) {
        _setFocus(hit);
      }
    } else {
      _candidate = hit;
    }

    final focus = _focusIndex;
    if (focus == null || _locked == focus || now - _pageShownAt < 700) {
      _dwellAccum = 0;
      _dwell.value = 0;
      return;
    }
    if (!eyesOpen) return; // pause (do not reset) while blinking
    _dwellAccum += dt;
    _dwell.value = (_dwellAccum / _dwellMs).clamp(0.0, 1.0);
    if (_dwellAccum >= _dwellMs) _activate(focus, byGaze: true);
  }

  /// Before calibration: keep the primary button of the page focused so a long
  /// blink still works.
  void _focusDefaultTarget() {
    if (_page != _EyePage.calibration) {
      if (_focusIndex != null) _setFocus(null);
      return;
    }
    final i = _targets.indexWhere(
      (t) => t.label == 'Start calibration' || t.label == 'Calibrate again',
    );
    final want = i < 0 ? null : i;
    if (want != _focusIndex) _setFocus(want);
  }

  bool get _gazeSelectionEnabled =>
      !(_page == _EyePage.calibration && _calibPhase == _CalibPhase.running) &&
      !_loadingSaved;

  int? _hitTest(Offset px) {
    int? best;
    // Snap to a nearby button when the pointer is just outside it, except
    // during the SOS countdown, where only a direct look at Cancel counts.
    var bestDist = _sosCountdown != null ? 0.0 : 56.0;
    for (var i = 0; i < _targets.length; i++) {
      final box = _targets[i].key.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize || !box.attached) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.inflate(4).contains(px)) return i;
      final dx = max(max(rect.left - px.dx, 0.0), px.dx - rect.right);
      final dy = max(max(rect.top - px.dy, 0.0), px.dy - rect.bottom);
      final d = sqrt(dx * dx + dy * dy);
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return best;
  }

  void _setFocus(int? index) {
    if (_locked != null && _locked != index) _locked = null;
    _dwellAccum = 0;
    _dwell.value = 0;
    setState(() => _focusIndex = index);
  }

  void _activate(int index, {required bool byGaze}) {
    if (index < 0 || index >= _targets.length) return;
    final target = _targets[index];
    _dwellAccum = target.repeat ? -600 : 0;
    _dwell.value = 0;
    if (!target.repeat) _locked = index;
    if (byGaze) {
      _correctDrift(target);
      HapticFeedback.selectionClick();
      setState(() => _flashIndex = index);
      Future<void>.delayed(const Duration(milliseconds: 260), () {
        if (mounted && _flashIndex == index) setState(() => _flashIndex = null);
      });
    }
    target.onActivate();
  }

  /// When something small is selected by gaze, the person was looking at it:
  /// nudge the pointer offset toward it so slow drift is corrected.
  void _correctDrift(_GazeTarget target) {
    final cursor = _cursor.value;
    if (cursor == null || _model == null) return;
    final box = target.key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final size = MediaQuery.sizeOf(context);
    if (box.size.width > size.width * 0.3 ||
        box.size.height > size.height * 0.25) {
      return;
    }
    final center = box.localToGlobal(box.size.center(Offset.zero));
    final err =
        Offset(center.dx / size.width, center.dy / size.height) - cursor;
    if (err.distance > 0.2) return;
    _bias = Offset(
      (_bias.dx + err.dx * 0.2).clamp(-0.12, 0.12),
      (_bias.dy + err.dy * 0.2).clamp(-0.12, 0.12),
    );
  }

  void _onGesture(EyeGesture gesture, double now) {
    if (!_gazeSelectionEnabled) return;
    switch (gesture) {
      case EyeGesture.select:
        final focus = _focusIndex;
        if (focus != null) {
          _activate(focus, byGaze: true);
        } else {
          _showHint(
            'Look at a button first, then close your eyes briefly to select it.',
          );
        }
      case EyeGesture.back:
        if (_sosCountdown != null) {
          _cancelSos();
        } else if (_page == _EyePage.communicate && _composeForConnect) {
          _goTo(_EyePage.connect);
        } else if (_page == _EyePage.dashboard ||
            _page == _EyePage.calibration) {
          _showHint('Double blink: going back.');
          _exit();
        } else {
          _showHint('Double blink: back to the dashboard.');
          _goTo(_EyePage.dashboard);
        }
      case EyeGesture.emergency:
        _startSos();
    }
  }

  // ===========================================================================
  // Navigation and actions
  // ===========================================================================

  void _goTo(_EyePage page) {
    if (page == _EyePage.dashboard && _pendingConnect) {
      _pendingConnect = false;
      page = _EyePage.connect;
    }
    if (page != _EyePage.communicate) _composeForConnect = false;
    setState(() {
      _page = page;
      _focusIndex = null;
      _flashIndex = null; // indexes refer to the old page's buttons
      _candidate = null;
      _locked = null;
      _dwellAccum = 0;
      _pageShownAt = _now;
    });
    _dwell.value = 0;
  }

  void _goNextModule() {
    _goTo(switch (_page) {
      _EyePage.communicate => _EyePage.learn,
      _EyePage.learn => _EyePage.games,
      _EyePage.games => _EyePage.smart,
      _EyePage.smart => _EyePage.communicate,
      _ => _EyePage.dashboard,
    });
  }

  void _goPrevModule() {
    _goTo(switch (_page) {
      _EyePage.learn => _EyePage.communicate,
      _EyePage.games => _EyePage.learn,
      _EyePage.smart => _EyePage.games,
      _ => _EyePage.dashboard,
    });
  }

  void _exit() => Navigator.of(context).maybePop();

  void _showHint(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(milliseconds: 2200),
        ),
      );
  }

  Future<void> _speakText(String text, {bool clearAfterSpeak = false}) async {
    final content = text.trim();
    if (content.isEmpty) {
      _showHint('Type something first.');
      return;
    }
    await _tts.speak(content);
    if (clearAfterSpeak && mounted) setState(() => _typedText = '');
  }

  // ===========================================================================
  // Connect (talk with a Vocal or Deaf mode user on another device)
  // ===========================================================================

  /// Messages from the other person are read aloud; outside the Connect page
  /// they also pop up as a hint.
  void _onConnectIncoming(ConnectMessage m) {
    if (!mounted || _connect.myMode != ConnectMode.eye) return;
    final line = m.system ? m.text : '${m.name} says: ${m.text}';
    unawaited(_tts.speak(line, interrupt: false));
    if (_page != _EyePage.connect) _showHint(line);
    setState(() {});
  }

  void _onConnectChanged() {
    if (mounted && _page == _EyePage.connect) setState(() {});
  }

  Future<String> _connectName() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('connect_name');
      if (saved != null && saved.trim().isNotEmpty) return saved.trim();
    } catch (_) {}
    return 'Eye user';
  }

  Future<void> _connectCreate() async {
    final ok = await _connect.createAndJoin(
      name: await _connectName(),
      mode: ConnectMode.eye,
    );
    if (!mounted) return;
    setState(() {});
    final code = _connect.roomCode ?? '';
    unawaited(
      _tts.speak(
        ok
            ? 'Room created. The code is ${code.split('').join(' ')}.'
            : (_connect.error ?? 'The room could not be created.'),
      ),
    );
  }

  Future<void> _connectSend(String text) async {
    final ok = await _connect.send(text);
    if (!mounted) return;
    _showHint(ok ? 'Sent: $text' : (_connect.error ?? 'Message not sent.'));
    setState(() {});
  }

  Future<void> _sendTypedToConnect() async {
    final text = _typedText.trim();
    if (text.isEmpty) {
      _showHint('Type something first.');
      return;
    }
    await _connectSend(text);
    if (!mounted) return;
    setState(() => _typedText = '');
    _goTo(_EyePage.connect);
  }

  void _readLastAloud() {
    final last = _connect.messages
        .where((m) => !m.system && m.memberId != _connect.memberId)
        .lastOrNull;
    unawaited(
      _tts.speak(
        last == null
            ? 'No messages from the others yet.'
            : '${last.name} said: ${last.text}',
      ),
    );
  }

  Future<void> _connectLeave() async {
    await _connect.leave();
    if (mounted) setState(() {});
  }

  void _type(String s) => setState(() => _typedText += s);

  void _backspace() => setState(() {
    if (_typedText.isNotEmpty) {
      _typedText = _typedText.substring(0, _typedText.length - 1);
    }
  });

  void _hitTarget() => setState(() {
    _targetHits += 1;
    final r = Random();
    _targetPos = Offset(0.2 + r.nextDouble() * 0.6, 0.2 + r.nextDouble() * 0.6);
  });

  void _hitReaction() {
    if (!_reactionReady) {
      _showHint('Wait for the circle to turn green.');
      return;
    }
    setState(() {
      _reactionHits += 1;
      _reactionReady = false;
    });
  }

  // ---- SOS (with a short cancel window so it is never sent by accident) ----

  void _startSos() {
    if (_sosCountdown != null) return;
    setState(() {
      _sosCountdown = 5;
      _focusIndex = null;
      _flashIndex = null;
      _locked = null;
      _pageShownAt = _now;
    });
    unawaited(
      _tts.speak(
        'Emergency. Sending help in 5 seconds. Look at cancel to stop.',
      ),
    );
    _sosTimer?.cancel();
    _sosTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      final left = (_sosCountdown ?? 0) - 1;
      if (left <= 0) {
        t.cancel();
        _sendSos();
      } else {
        setState(() => _sosCountdown = left);
      }
    });
  }

  void _cancelSos() {
    _sosTimer?.cancel();
    setState(() {
      _sosCountdown = null;
      _focusIndex = null;
      _flashIndex = null;
      _pageShownAt = _now;
    });
    unawaited(_tts.speak('Emergency cancelled.'));
  }

  void _sendSos() {
    _sosTimer?.cancel();
    setState(() {
      _sosCountdown = null;
      _sosArmed = true;
      _focusIndex = null;
      _flashIndex = null;
      _pageShownAt = _now;
    });
    unawaited(_tts.speak('Emergency alert sent. Help is being called.'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Emergency alert sent — help flow triggered'),
        duration: Duration(seconds: 4),
        backgroundColor: Color(0xFFB71C1C),
      ),
    );
  }

  // ===========================================================================
  // Calibration
  // ===========================================================================

  void _startCalibration() {
    if (!_faceDetected) {
      _showHint(
        _cameraError
            ? 'The camera is not available, so calibration cannot run. You can still use touch.'
            : 'Face the camera in good light first.',
      );
      return;
    }
    _calibSamples.clear();
    _filter.reset();
    _blink.reset();
    _bias = Offset.zero;
    setState(() {
      _page = _EyePage.calibration;
      _calibPhase = _CalibPhase.running;
      _calibIndex = 0;
      _autoStartIn = null;
      _autoContinueIn = null;
      _focusIndex = null;
    });
    _pointStart = _now;
    _pointSamples = 0;
    _calibElapsed.value = 0;
    _cursor.value = null;
  }

  void _collectCalibrationSample(GazeFrame f, bool eyesOpen, double now) {
    final elapsed = now - _pointStart;
    _calibElapsed.value = elapsed;
    // Give the eyes time to land on the dot before recording.
    if (eyesOpen && elapsed > 650) {
      _calibSamples.add(GazeSample(f.features, _calibPoints[_calibIndex]));
      _pointSamples++;
    }
    final enough = _pointSamples >= 22 && elapsed > 1500;
    if (enough || elapsed > 4500) {
      if (_calibIndex + 1 >= _calibPoints.length) {
        _finishCalibration();
      } else {
        setState(() => _calibIndex++);
        _pointStart = now;
        _pointSamples = 0;
        _calibElapsed.value = 0;
      }
    }
  }

  void _finishCalibration() {
    final model = GazeModel.fit(_calibSamples);
    _filter.reset();
    _bias = Offset.zero;
    if (model == null) {
      setState(() {
        _calibPhase = _CalibPhase.done;
        _calibResult = 'failed';
        _pageShownAt = _now;
      });
      unawaited(
        _tts.speak(
          'Calibration did not work. Keep your face in view and try again.',
        ),
      );
      return;
    }
    _model = model;
    unawaited(_saveCalibration(model));
    setState(() {
      _calibPhase = _CalibPhase.done;
      _calibResult = model.quality;
      _autoContinueIn = model.quality == 'poor' ? null : 4;
      _pageShownAt = _now;
    });
    unawaited(
      _tts.speak(switch (model.quality) {
        'good' => 'Calibration complete. Accuracy is good.',
        'fair' => 'Calibration complete. Accuracy is fair.',
        _ => 'Calibration complete, but accuracy is low. You can try again.',
      }),
    );
    if (_autoContinueIn != null) _runAutoContinue();
  }

  void _runAutoContinue() {
    Future<void>.delayed(const Duration(seconds: 1), () {
      if (!mounted ||
          _page != _EyePage.calibration ||
          _calibPhase != _CalibPhase.done) {
        return;
      }
      final left = _autoContinueIn;
      if (left == null) return;
      if (left <= 1) {
        _goTo(_EyePage.dashboard);
      } else {
        setState(() => _autoContinueIn = left - 1);
        _runAutoContinue();
      }
    });
  }

  void _openCalibration() {
    setState(() {
      _calibPhase = _CalibPhase.intro;
      _autoStartEnabled = true;
      _faceGoodSince = null;
      _autoStartIn = null;
      _autoContinueIn = null;
    });
    _goTo(_EyePage.calibration);
  }

  // ===========================================================================
  // Build
  // ===========================================================================

  /// Registers [child] as something that can be chosen by gaze (and by touch
  /// through its own button), and draws the focus highlight around it.
  Widget _target({
    required String label,
    required VoidCallback onActivate,
    required Widget child,
    bool repeat = false,
    bool modal = false,
    double radius = 14,
  }) {
    if (_sosCountdown != null && !modal) return child;
    final index = _targets.length;
    if (_keys.length <= index) _keys.add(GlobalKey());
    final key = _keys[index];
    _targets.add(_GazeTarget(key, label, onActivate, repeat: repeat));
    final focused = _focusIndex == index;
    final flashing = _flashIndex == index;
    return AnimatedContainer(
      key: key,
      duration: const Duration(milliseconds: 120),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius + 3),
        border: Border.all(
          color: flashing
              ? const Color(0xFF69F0AE)
              : focused
              ? _focus
              : Colors.transparent,
          width: 3,
        ),
        boxShadow: focused
            ? [BoxShadow(color: _focus.withValues(alpha: 0.35), blurRadius: 14)]
            : null,
      ),
      padding: const EdgeInsets.all(2),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    _targets.clear();
    final size = MediaQuery.sizeOf(context);
    final calibrating =
        _page == _EyePage.calibration && _calibPhase == _CalibPhase.running;
    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        children: [
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 44, 16, 16),
              child: _loadingSaved
                  ? const Center(
                      child: CircularProgressIndicator(color: _accent),
                    )
                  : switch (_page) {
                      _EyePage.calibration =>
                        _calibPhase == _CalibPhase.done
                            ? _buildCalibrationDone()
                            : _buildCalibrationIntro(),
                      _EyePage.dashboard => _buildDashboard(),
                      _EyePage.communicate => _buildCommunicate(),
                      _EyePage.learn => _buildLearn(),
                      _EyePage.games => _buildGames(),
                      _EyePage.smart => _buildSmartControl(),
                      _EyePage.connect => _buildConnect(),
                    },
            ),
          ),
          if (calibrating) Positioned.fill(child: _buildCalibrationRun(size)),
          if (!calibrating)
            Positioned(
              top: MediaQuery.paddingOf(context).top + 6,
              left: 0,
              right: 0,
              child: Center(child: _buildStatusPill()),
            ),
          if (_sosCountdown != null) Positioned.fill(child: _buildSosOverlay()),
          if (!calibrating)
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<Offset?>(
                  valueListenable: _cursor,
                  builder: (context, cursor, _) {
                    if (cursor == null || !_faceDetected) {
                      return const SizedBox.shrink();
                    }
                    return Stack(
                      children: [
                        Positioned(
                          left: cursor.dx * size.width - 20,
                          top: cursor.dy * size.height - 20,
                          child: ValueListenableBuilder<double>(
                            valueListenable: _dwell,
                            builder: (context, progress, _) => CustomPaint(
                              size: const Size(40, 40),
                              painter: _CursorPainter(progress, _accent),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStatusPill() {
    final dotColor = _cameraError
        ? const Color(0xFFEF5350)
        : _faceDetected
        ? const Color(0xFF66BB6A)
        : const Color(0xFFFFCA28);
    final calibrated = _model != null;
    final status = _cameraError
        ? _cameraStatus
        : _faceDetected
        ? (calibrated
              ? 'Eye tracking on · look 1 s or close eyes ½ s to select'
              : 'Face found · calibrate for accurate pointing')
        : (_cameraStatus == 'Tracking'
              ? 'Looking for your face…'
              : _cameraStatus);
    return GestureDetector(
      onTap: () => setState(() => _showDetails = !_showDetails),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        constraints: const BoxConstraints(maxWidth: 460),
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: dotColor.withValues(alpha: 0.6)),
        ),
        child: DefaultTextStyle(
          style: const TextStyle(color: Colors.white, fontSize: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 9, color: dotColor),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      status,
                      overflow: TextOverflow.ellipsis,
                      maxLines: _showDetails ? 3 : 1,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    _showDetails ? Icons.expand_less : Icons.help_outline,
                    size: 14,
                    color: Colors.white70,
                  ),
                ],
              ),
              if (_showDetails) ...[
                const SizedBox(height: 6),
                const Text(
                  'Look at a button for about two seconds to select it, or close both eyes '
                  'for half a second. Blink twice quickly = back. Blink three times = SOS. '
                  'Normal blinking is ignored.',
                  textAlign: TextAlign.center,
                ),
                if (_model != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Calibration accuracy: ${_model!.quality}',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---- calibration pages ----

  Widget _buildCalibrationIntro() {
    return Column(
      children: [
        Row(
          children: [
            _target(
              label: 'Exit',
              onActivate: _exit,
              radius: 24,
              child: _iconButton(Icons.close_rounded, 'Exit EyeUnlock', _exit),
            ),
            const Expanded(
              child: Text(
                'Eye Calibration',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 56),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _panel,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _border, width: 2),
            ),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  ValueListenableBuilder<(Offset, double)>(
                    valueListenable: _facePos,
                    builder: (context, pos, _) => _FaceGuide(
                      detected: _faceDetected,
                      center: pos.$1,
                      size: pos.$2,
                      good: _faceDetected && _faceWellPlaced(pos.$1, pos.$2),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Dots will appear around the screen, one at a time.\n'
                    'Follow each dot with your EYES and keep your head still.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFFB8D5FF),
                      fontSize: 17,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'It takes about 25 seconds. Sit at arm\'s length, face the screen, '
                    'and make sure your face is well lit.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white60,
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      _cameraError
                          ? _cameraStatus
                          : _autoStartIn != null
                          ? 'Starting automatically in $_autoStartIn…'
                          : _faceDetected
                          ? 'Hold still — calibration starts by itself, or select Start.'
                          : 'Waiting for the camera to see your face…',
                      key: ValueKey('$_autoStartIn$_faceDetected$_cameraError'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _autoStartIn != null ? _accent : Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _target(
                label: 'Skip',
                onActivate: () => _goTo(_EyePage.dashboard),
                child: _largeButton(
                  label: _model != null
                      ? 'Use last calibration'
                      : 'Skip (use touch)',
                  color: const Color(0xFF2B3F61),
                  onTap: () => _goTo(_EyePage.dashboard),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _cameraError
                  ? _target(
                      label: 'Allow camera',
                      onActivate: () => unawaited(_initCamera()),
                      child: _largeButton(
                        label: 'Allow camera',
                        color: _accent,
                        textColor: Colors.black,
                        onTap: () => unawaited(_initCamera()),
                      ),
                    )
                  : _target(
                      label: 'Start calibration',
                      onActivate: _startCalibration,
                      child: _largeButton(
                        label: 'Start Calibration',
                        color: _accent,
                        textColor: Colors.black,
                        onTap: _startCalibration,
                      ),
                    ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCalibrationRun(Size size) {
    final point = _calibPoints[_calibIndex];
    return Container(
      color: _bg,
      child: Stack(
        children: [
          Align(
            alignment: const Alignment(0, -0.28),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Look at the dot  ·  ${_calibIndex + 1} of ${_calibPoints.length}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _faceDetected
                        ? 'Move only your eyes'
                        : 'Face not visible — look at the screen',
                    style: TextStyle(
                      color: _faceDetected
                          ? Colors.white38
                          : const Color(0xFFFFCA28),
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _calibPhase = _CalibPhase.intro;
                      _autoStartEnabled = false;
                    }),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white38,
                      size: 18,
                    ),
                    label: const Text(
                      'Cancel',
                      style: TextStyle(color: Colors.white38),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            left: point.dx * size.width - 30,
            top: point.dy * size.height - 30,
            child: ValueListenableBuilder<double>(
              valueListenable: _calibElapsed,
              builder: (context, elapsed, _) => CustomPaint(
                size: const Size(60, 60),
                painter: _CalibDotPainter(
                  shrink: (elapsed / 650).clamp(0.0, 1.0),
                  progress: ((elapsed - 650) / 900).clamp(0.0, 1.0),
                  color: _accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCalibrationDone() {
    final failed = _calibResult == 'failed';
    final (title, detail, color) = switch (_calibResult) {
      'good' => (
        'Calibration complete',
        'Accuracy: Good',
        const Color(0xFF66BB6A),
      ),
      'fair' => (
        'Calibration complete',
        'Accuracy: Fair — redo it in better light for more precision',
        const Color(0xFFFFCA28),
      ),
      'poor' => (
        'Calibration complete',
        'Accuracy: Low — try again, keeping your head still',
        const Color(0xFFFF8A65),
      ),
      _ => (
        'Calibration did not work',
        'Keep your face in view and your eyes open, then try again',
        const Color(0xFFEF5350),
      ),
    };
    return Column(
      children: [
        const SizedBox(height: 12),
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: _panel,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _border, width: 2),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  failed
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_rounded,
                  color: color,
                  size: 72,
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  detail,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: color, fontSize: 16),
                ),
                if (_autoContinueIn != null) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Opening EyeUnlock in $_autoContinueIn…',
                    style: const TextStyle(color: Colors.white60, fontSize: 15),
                  ),
                ],
                if (!failed) ...[
                  const SizedBox(height: 18),
                  const Text(
                    'Try it: look at a button below until the ring around the pointer fills.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54, fontSize: 14),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _target(
                label: 'Calibrate again',
                onActivate: _startCalibration,
                child: _largeButton(
                  label: 'Calibrate again',
                  color: const Color(0xFF2B3F61),
                  onTap: _startCalibration,
                ),
              ),
            ),
            if (!failed) ...[
              const SizedBox(width: 12),
              Expanded(
                child: _target(
                  label: 'Start EyeUnlock',
                  onActivate: () => _goTo(_EyePage.dashboard),
                  child: _largeButton(
                    label: 'Start EyeUnlock',
                    color: _accent,
                    textColor: Colors.black,
                    onTap: () => _goTo(_EyePage.dashboard),
                  ),
                ),
              ),
            ] else ...[
              const SizedBox(width: 12),
              Expanded(
                child: _target(
                  label: 'Use touch',
                  onActivate: () => _goTo(_EyePage.dashboard),
                  child: _largeButton(
                    label: 'Continue with touch',
                    color: const Color(0xFF2B3F61),
                    onTap: () => _goTo(_EyePage.dashboard),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  // ---- main pages ----

  Widget _buildDashboard() {
    return Column(
      children: [
        Row(
          children: [
            _target(
              label: 'Exit',
              onActivate: _exit,
              radius: 24,
              child: _iconButton(
                Icons.arrow_back_ios_new_rounded,
                'Exit EyeUnlock',
                _exit,
              ),
            ),
            const Expanded(
              child: Text(
                'EyeUnlock Dashboard',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            _target(
              label: 'Calibrate again',
              onActivate: _openCalibration,
              radius: 24,
              child: _iconButton(
                Icons.center_focus_strong_rounded,
                'Calibrate again',
                _openCalibration,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const gap = 14.0;
              final w = (constraints.maxWidth - gap) / 2;
              final h = (constraints.maxHeight - gap * 2) / 2.6;
              Widget card(
                IconData icon,
                String label,
                Color color,
                _EyePage page,
              ) => SizedBox(
                width: w,
                height: h,
                child: _target(
                  label: label,
                  onActivate: () => _goTo(page),
                  radius: 20,
                  child: _dashboardCard(icon, label, color, () => _goTo(page)),
                ),
              );
              return Column(
                children: [
                  Row(
                    children: [
                      card(
                        Icons.chat_bubble_outline,
                        'Communicate',
                        const Color(0xFF40C4FF),
                        _EyePage.communicate,
                      ),
                      const SizedBox(width: gap),
                      card(
                        Icons.menu_book_outlined,
                        'Learn',
                        const Color(0xFF80CBC4),
                        _EyePage.learn,
                      ),
                    ],
                  ),
                  const SizedBox(height: gap),
                  Row(
                    children: [
                      card(
                        Icons.sports_esports_outlined,
                        'Games',
                        const Color(0xFFFFCC80),
                        _EyePage.games,
                      ),
                      const SizedBox(width: gap),
                      card(
                        Icons.settings_remote_outlined,
                        'Smart Control',
                        const Color(0xFFCE93D8),
                        _EyePage.smart,
                      ),
                    ],
                  ),
                  const SizedBox(height: gap),
                  SizedBox(
                    width: constraints.maxWidth,
                    height: h * 0.6,
                    child: _target(
                      label: 'Connect',
                      onActivate: () => _goTo(_EyePage.connect),
                      radius: 20,
                      child: _dashboardCard(
                        Icons.connect_without_contact_rounded,
                        'Connect · talk to Vocal & Deaf users',
                        const Color(0xFF69F0AE),
                        () => _goTo(_EyePage.connect),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCommunicate() {
    const rows = ['QWERTYUIOP', 'ASDFGHJKL', 'ZXCVBNM'];
    final compose = _composeForConnect;
    void submit() => compose
        ? unawaited(_sendTypedToConnect())
        : unawaited(_speakText(_typedText, clearAfterSpeak: true));
    return Column(
      children: [
        _sectionHeader(
          compose ? 'Type your message' : 'Communicate',
          onBack: compose ? () => _goTo(_EyePage.connect) : null,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 84,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _panel,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _border),
                ),
                child: SingleChildScrollView(
                  reverse: true,
                  child: Text(
                    _typedText.isEmpty
                        ? 'Typed text appears here...'
                        : _typedText,
                    style: TextStyle(
                      color: _typedText.isEmpty ? Colors.white38 : Colors.white,
                      fontSize: 22,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 84,
              width: 112,
              child: _target(
                label: compose ? 'Send' : 'Speak',
                onActivate: submit,
                child: ValueListenableBuilder<bool>(
                  valueListenable: _tts.speaking,
                  builder: (context, speaking, _) => _largeButton(
                    label: compose
                        ? 'Send'
                        : speaking
                        ? 'Speaking…'
                        : 'Speak',
                    color: compose
                        ? const Color(0xFF69F0AE)
                        : speaking
                        ? const Color(0xFF26A69A)
                        : _accent,
                    textColor: Colors.black,
                    height: 76,
                    onTap: submit,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const rowGap = 6.0;
              final rowHeight = (constraints.maxHeight - rowGap * 3) / 4;
              Widget key(String label, VoidCallback onTap, {int flex = 1}) =>
                  Expanded(
                    flex: flex,
                    child: _target(
                      label: label,
                      onActivate: onTap,
                      // Only Back repeats while you keep looking at it; other
                      // keys need a short look away so a resting gaze never
                      // types the same letter again and again.
                      repeat: label == 'Back',
                      radius: 10,
                      child: _keyButton(label, onTap),
                    ),
                  );
              return Column(
                children: [
                  for (final row in rows) ...[
                    SizedBox(
                      height: rowHeight,
                      child: Row(
                        children: [
                          for (final ch in row.split(''))
                            key(ch, () => _type(ch)),
                        ],
                      ),
                    ),
                    const SizedBox(height: rowGap),
                  ],
                  SizedBox(
                    height: rowHeight,
                    child: Row(
                      children: [
                        key('Space', () => _type(' '), flex: 2),
                        key('Back', _backspace),
                        key('Enter', submit),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          decoration: BoxDecoration(
            color: _panel,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Quick Phrases',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 6),
              for (var r = 0; r < 3; r++)
                Padding(
                  padding: EdgeInsets.only(top: r == 0 ? 0 : 6),
                  child: Row(
                    children: [
                      for (var c = 0; c < 3; c++)
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(left: c == 0 ? 0 : 6),
                            child: _phraseButton(_quickPhrases[r * 3 + c]),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _bottomNav(),
      ],
    );
  }

  Widget _buildConnect() {
    final c = _connect;
    final panel = BoxDecoration(
      color: _panel,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _border),
    );
    if (!c.inRoom) {
      return Column(
        children: [
          _sectionHeader('Connect'),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: panel,
            child: Text(
              c.error ??
                  'Talk with someone on another device who uses Vocal mode '
                      '(speech) or Deaf mode (text). Look at "Create room" to get '
                      'a code, then give the code or link to the other person.',
              style: const TextStyle(color: Colors.white, fontSize: 20, height: 1.4),
            ),
          ),
          const Spacer(),
          _target(
            label: 'Create room',
            onActivate: () => unawaited(_connectCreate()),
            child: _largeButton(
              label: c.status == ConnectStatus.joining
                  ? 'Creating…'
                  : 'Create room',
              color: const Color(0xFF69F0AE),
              textColor: Colors.black,
              height: 110,
              fontSize: 26,
              onTap: () => unawaited(_connectCreate()),
            ),
          ),
          const Spacer(),
        ],
      );
    }
    final others = c.others;
    final recent = c.messages.length > 6
        ? c.messages.sublist(c.messages.length - 6)
        : c.messages;
    final link = c.lanShareLinks.isNotEmpty ? c.lanShareLinks.first : c.shareLink;
    return Column(
      children: [
        _sectionHeader('Connect · Room ${c.roomCode}'),
        const SizedBox(height: 8),
        Text(
          others.isEmpty
              ? 'Waiting for someone to join. Code ${c.roomCode}${link == null ? '' : ' · $link'}'
              : 'With ${others.map((m) => '${m.name} (${m.mode.label})').join(', ')}',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70, fontSize: 15),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: panel,
            child: recent.isEmpty
                ? const Center(
                    child: Text(
                      'Messages appear here and are read aloud.',
                      style: TextStyle(color: Colors.white38, fontSize: 18),
                    ),
                  )
                : ListView(
                    reverse: true,
                    children: [
                      for (final m in recent.reversed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            m.system
                                ? m.text
                                : m.memberId == c.memberId
                                ? 'You: ${m.text}'
                                : '${m.name}: ${m.text}',
                            style: TextStyle(
                              color: m.system
                                  ? Colors.white38
                                  : m.memberId == c.memberId
                                  ? const Color(0xFF69F0AE)
                                  : Colors.white,
                              fontSize: m.system ? 15 : 22,
                              fontWeight: m.system
                                  ? FontWeight.w400
                                  : FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 10),
        for (var r = 0; r < 3; r++)
          Padding(
            padding: EdgeInsets.only(top: r == 0 ? 0 : 8),
            child: Row(
              children: [
                for (var col = 0; col < 3; col++)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: col == 0 ? 0 : 8),
                      child: Builder(
                        builder: (_) {
                          final phrase = _quickPhrases[r * 3 + col];
                          void send() => unawaited(_connectSend(phrase));
                          return _target(
                            label: 'Send $phrase',
                            onActivate: send,
                            radius: 10,
                            child: _largeButton(
                              label: phrase,
                              color: const Color(0xFF2B3F61),
                              height: 52,
                              fontSize: 16,
                              onTap: send,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: _target(
                label: 'Type a message',
                onActivate: _openComposer,
                child: _largeButton(
                  label: 'Type a message',
                  color: _accent,
                  textColor: Colors.black,
                  onTap: _openComposer,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _target(
                label: 'Read last aloud',
                onActivate: _readLastAloud,
                child: _largeButton(
                  label: 'Read last',
                  color: const Color(0xFF2B3F61),
                  onTap: _readLastAloud,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _target(
                label: 'Leave room',
                onActivate: () => unawaited(_connectLeave()),
                child: _largeButton(
                  label: 'Leave',
                  color: const Color(0xFF7F1D1D),
                  onTap: () => unawaited(_connectLeave()),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _openComposer() {
    setState(() => _typedText = '');
    _goTo(_EyePage.communicate);
    setState(() => _composeForConnect = true);
  }

  Widget _buildLearn() {
    return Column(
      children: [
        _sectionHeader('Learn'),
        const SizedBox(height: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const gap = 10.0;
              final cols = constraints.maxWidth > 700 ? 3 : 2;
              final rowsCount = (6 / cols).ceil();
              final w = (constraints.maxWidth - gap * (cols - 1)) / cols;
              final h =
                  (constraints.maxHeight - gap * (rowsCount - 1)) / rowsCount;
              Widget video(int i) => SizedBox(
                width: w,
                height: h,
                child: _target(
                  label: 'Video ${i + 1}',
                  onActivate: () => _showHint('Opened video ${i + 1}'),
                  child: Material(
                    color: _panel,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _showHint('Opened video ${i + 1}'),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: _border),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.play_circle_fill_rounded,
                              color: Color(0xFF40C4FF),
                              size: 44,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Video ${i + 1}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
              return Column(
                children: [
                  for (var r = 0; r < rowsCount; r++) ...[
                    if (r > 0) const SizedBox(height: gap),
                    Row(
                      children: [
                        for (var c = 0; c < cols; c++) ...[
                          if (c > 0) const SizedBox(width: gap),
                          if (r * cols + c < 6)
                            video(r * cols + c)
                          else
                            SizedBox(width: w),
                        ],
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        _bottomNav(),
      ],
    );
  }

  Widget _buildGames() {
    return Column(
      children: [
        _sectionHeader('Games'),
        const SizedBox(height: 10),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: _target(
                  label: 'Tap Target',
                  onActivate: _hitTarget,
                  child: _gamePanel(
                    title: 'Tap Target',
                    hint: 'Select this panel to hit the target',
                    color: const Color(0xFFFFB74D),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 130,
                          height: 130,
                          child: Stack(
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1B2335),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              AnimatedAlign(
                                duration: const Duration(milliseconds: 250),
                                alignment: Alignment(
                                  _targetPos.dx * 2 - 1,
                                  _targetPos.dy * 2 - 1,
                                ),
                                child: GestureDetector(
                                  onTap: _hitTarget,
                                  child: Container(
                                    width: 42,
                                    height: 42,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFFF7043),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Hits: $_targetHits',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _target(
                  label: 'Reaction',
                  onActivate: _hitReaction,
                  child: _gamePanel(
                    title: 'Reaction',
                    hint: 'Select when the circle turns green',
                    color: const Color(0xFF81C784),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          onTap: _hitReaction,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 98,
                            height: 98,
                            decoration: BoxDecoration(
                              color: _reactionReady
                                  ? const Color(0xFF66BB6A)
                                  : const Color(0xFF455A64),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Score: $_reactionHits',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        _bottomNav(),
      ],
    );
  }

  Widget _buildSmartControl() {
    return Column(
      children: [
        _sectionHeader('Smart Control'),
        const SizedBox(height: 10),
        Expanded(
          child: Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: _target(
                        label: 'Light',
                        onActivate: () => setState(() => _lightOn = !_lightOn),
                        radius: 16,
                        child: _toggleTile(
                          label: 'Light',
                          icon: Icons.lightbulb_outline_rounded,
                          enabled: _lightOn,
                          onTap: () => setState(() => _lightOn = !_lightOn),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _target(
                        label: 'Fan',
                        onActivate: () => setState(() => _fanOn = !_fanOn),
                        radius: 16,
                        child: _toggleTile(
                          label: 'Fan',
                          icon: Icons.air_rounded,
                          enabled: _fanOn,
                          onTap: () => setState(() => _fanOn = !_fanOn),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: _target(
                  label: 'SOS',
                  onActivate: _startSos,
                  child: _largeButton(
                    label: _sosArmed
                        ? 'SOS Sent — select to send again'
                        : 'SOS Emergency',
                    color: const Color(0xFFE53935),
                    height: double.infinity,
                    fontSize: 22,
                    onTap: _startSos,
                  ),
                ),
              ),
            ],
          ),
        ),
        _bottomNav(),
      ],
    );
  }

  Widget _buildSosOverlay() {
    return Container(
      color: const Color(0xEE3B0A0A),
      padding: const EdgeInsets.all(24),
      child: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.sos_rounded, color: Colors.white, size: 72),
            const SizedBox(height: 12),
            Text(
              'Sending emergency alert in $_sosCountdown',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Look at Cancel (or blink twice) to stop.\nIf you need help, just wait.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 16),
            ),
            const SizedBox(height: 28),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Row(
                children: [
                  Expanded(
                    child: _target(
                      label: 'Cancel',
                      onActivate: _cancelSos,
                      modal: true,
                      child: _largeButton(
                        label: 'Cancel',
                        color: Colors.white,
                        textColor: const Color(0xFFB71C1C),
                        height: 110,
                        fontSize: 24,
                        onTap: _cancelSos,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  // Touch only: a resting gaze must never shorten the cancel
                  // window. By eye, the alert is sent when the count ends.
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: _largeButton(
                        label: 'Send now',
                        color: const Color(0xFFE53935),
                        height: 110,
                        fontSize: 24,
                        onTap: _sendSos,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- building blocks ----

  Widget _phraseButton(String phrase) {
    void say() {
      setState(() => _typedText = phrase);
      unawaited(_speakText(phrase));
    }

    return _target(
      label: phrase,
      onActivate: say,
      radius: 10,
      child: _largeButton(
        label: phrase,
        color: const Color(0xFF2B3F61),
        height: 44,
        fontSize: 14,
        onTap: say,
      ),
    );
  }

  Widget _sectionHeader(String title, {VoidCallback? onBack}) {
    final back = onBack ?? () => _goTo(_EyePage.dashboard);
    return Row(
      children: [
        _target(
          label: 'Back to dashboard',
          onActivate: back,
          radius: 24,
          child: _iconButton(
            Icons.arrow_back_ios_new_rounded,
            'Back to dashboard',
            back,
          ),
        ),
        Expanded(
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 56),
      ],
    );
  }

  Widget _iconButton(IconData icon, String tooltip, VoidCallback onTap) {
    return SizedBox(
      width: 52,
      height: 52,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        icon: Icon(icon, color: Colors.white, size: 24),
      ),
    );
  }

  Widget _dashboardCard(
    IconData icon,
    String label,
    Color color,
    VoidCallback onTap,
  ) {
    return Material(
      color: _panel,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _border, width: 2),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 52, color: color),
              const SizedBox(height: 10),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _gamePanel({
    required String title,
    required String hint,
    required Color color,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            style: TextStyle(
              color: color,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white38, fontSize: 12),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _toggleTile({
    required String label,
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Material(
      color: enabled ? const Color(0xFF1B5E20) : _panel,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: enabled ? const Color(0xFF7CFF8A) : _border,
              width: 2,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: enabled ? const Color(0xFFFFF176) : Colors.white54,
                size: 40,
              ),
              const SizedBox(height: 8),
              Text(
                '$label ${enabled ? 'ON' : 'OFF'}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _keyButton(String label, VoidCallback onTap) {
    return SizedBox(
      height: double.infinity,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: _panel,
          foregroundColor: Colors.white,
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _border, width: 1.4),
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }

  Widget _largeButton({
    required String label,
    required Color color,
    required VoidCallback onTap,
    Color textColor = Colors.white,
    double height = 60,
    double fontSize = 19,
  }) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: textColor,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  Widget _bottomNav() {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: _target(
              label: 'Previous',
              onActivate: _goPrevModule,
              child: _largeButton(
                label: 'Previous',
                color: const Color(0xFF2B3F61),
                onTap: _goPrevModule,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _target(
              label: 'Next',
              onActivate: _goNextModule,
              child: _largeButton(
                label: 'Next',
                color: _accent,
                textColor: Colors.black,
                onTap: _goNextModule,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pointer with a ring that fills while looking at a button.
class _CursorPainter extends CustomPainter {
  _CursorPainter(this.progress, this.color);
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    canvas.drawCircle(
      c,
      9,
      Paint()..color = Colors.white.withValues(alpha: 0.95),
    );
    canvas.drawCircle(
      c,
      9,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.drawCircle(
      c,
      17,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    if (progress > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: 17),
        -pi / 2,
        2 * pi * progress,
        false,
        Paint()
          ..color = const Color(0xFFFFD54F)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 4,
      );
    }
  }

  @override
  bool shouldRepaint(_CursorPainter old) =>
      old.progress != progress || old.color != color;
}

/// Calibration dot: a ring that shrinks onto the point, then fills while
/// samples are recorded.
class _CalibDotPainter extends CustomPainter {
  _CalibDotPainter({
    required this.shrink,
    required this.progress,
    required this.color,
  });
  final double shrink;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final outer = 28 - 14 * Curves.easeOut.transform(shrink);
    canvas.drawCircle(
      c,
      outer,
      Paint()
        ..color = color.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    if (progress > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: outer),
        -pi / 2,
        2 * pi * progress,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 4,
      );
    }
    canvas.drawCircle(c, 7, Paint()..color = color);
    canvas.drawCircle(c, 2.5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_CalibDotPainter old) =>
      old.shrink != shrink || old.progress != progress;
}

/// Small "camera view" showing where the face is, so people can position
/// themselves before calibrating.
class _FaceGuide extends StatelessWidget {
  const _FaceGuide({
    required this.detected,
    required this.center,
    required this.size,
    required this.good,
  });

  final bool detected;
  final Offset center;
  final double size;
  final bool good;

  @override
  Widget build(BuildContext context) {
    const w = 200.0, h = 150.0;
    final color = !detected
        ? Colors.white24
        : good
        ? const Color(0xFF66BB6A)
        : const Color(0xFFFFCA28);
    String message;
    if (!detected) {
      message = 'Face not found';
    } else if (size < 0.16) {
      message = 'Move a little closer';
    } else if (size > 0.7) {
      message = 'Move a little back';
    } else if ((center.dx - 0.5).abs() >= 0.2 ||
        (center.dy - 0.5).abs() >= 0.22) {
      message = 'Center your face';
    } else {
      message = 'Good position';
    }
    final faceW = (size.clamp(0.1, 0.9)) * w;
    final faceH = faceW * 1.3;
    return Column(
      children: [
        Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: Colors.black26,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color, width: 2),
          ),
          child: Stack(
            children: [
              Center(
                child: Container(
                  width: w * 0.4,
                  height: h * 0.6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(60),
                    border: Border.all(color: Colors.white12, width: 1.5),
                  ),
                ),
              ),
              if (detected)
                Positioned(
                  left: center.dx * w - faceW / 2,
                  top: center.dy * h - faceH / 2,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: faceW,
                    height: faceH,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(faceW),
                      border: Border.all(color: color, width: 2),
                    ),
                    child: Icon(
                      Icons.face_rounded,
                      color: color,
                      size: faceW * 0.5,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          message,
          style: TextStyle(
            color: color,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
