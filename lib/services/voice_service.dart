import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'voice_log.dart';
import 'web_speech.dart';

typedef VoiceTextCallback = void Function(String text, bool isFinal);

/// App-wide speech recognizer that keeps listening until it is told to stop.
///
/// Why this class does its own "final result" detection: the browser
/// implementation of speech_to_text never marks a result as final, and the
/// native recognizers sometimes drop the final result when a session is
/// restarted. So a phrase is treated as finished when the recognizer says so,
/// when the user has been quiet for a moment, or when the session ends —
/// whichever comes first — and it is delivered exactly once.
class VoiceService {
  VoiceService();

  final SpeechToText _speech = SpeechToText();

  /// On the web the browser's own speech recognition is used directly
  /// (web/speech.js): it gives real final results and a real "is running"
  /// state. Null on Android/iOS, or if the browser cannot do it — then the
  /// speech_to_text plugin is used as before.
  final WebSpeechEngine? _web = kIsWeb ? WebSpeechEngine.create() : null;
  bool _webRunning = false;
  int _deliveredUtt = -1;
  int _pendingUtt = -1;
  static const Duration _webSettleDelay = Duration(milliseconds: 1600);

  VoiceTextCallback? _onText;

  /// The owner wants the mic on (false while the app is speaking or the
  /// screen that uses voice is closed).
  bool _wanted = false;

  /// The user paused voice control ("stop listening").
  bool _paused = false;

  bool _initialized = false;
  bool _starting = false;
  Timer? _restartTimer;
  Timer? _settleTimer;
  DateTime _lastStop = DateTime.fromMillisecondsSinceEpoch(0);
  int _hardErrors = 0;

  /// Text of the current session that was already delivered as final. The
  /// browser keeps appending to one transcript per session, so later phrases
  /// are the part after this prefix.
  String _consumed = '';

  /// Latest not-yet-delivered phrase.
  String _pending = '';

  /// How long the user must be quiet before a phrase counts as finished.
  static Duration get _settleDelay => kIsWeb
      ? const Duration(milliseconds: 1100)
      : const Duration(milliseconds: 1600);

  /// True while the recognizer is capturing audio (for mic indicators).
  final ValueNotifier<bool> listening = ValueNotifier<bool>(false);

  /// A user-facing explanation when the mic cannot work (blocked, missing,
  /// unsupported browser). Null when everything is fine.
  final ValueNotifier<String?> problem = ValueNotifier<String?>(null);

  bool get isListening => _web != null ? _webRunning : _speech.isListening;
  bool get isInitialized => _initialized;
  bool get isPaused => _paused;
  Future<bool> get hasPermission =>
      _web != null ? Future<bool>.value(true) : _speech.hasPermission;

  Future<bool> initialize() async {
    if (_initialized) return true;
    final web = _web;
    if (web != null) {
      web.onEvent = _handleWebEvent;
      _initialized = true;
      problem.value = null;
      VoiceLog.listener('initialize done (browser speech)', detail: null);
      return true;
    }
    try {
      _initialized = await _speech.initialize(
        onStatus: _handleStatus,
        onError: _handleError,
      );
    } catch (e, st) {
      VoiceLog.error('speech initialize failed', error: e, stack: st);
      _initialized = false;
    }
    // speech_to_text is a singleton that keeps the first listeners it was given;
    // make sure they are ours.
    _speech.statusListener = _handleStatus;
    _speech.errorListener = _handleError;
    if (!_initialized) {
      problem.value = kIsWeb
          ? 'Voice input is not available in this browser. Please use Google Chrome or Microsoft Edge.'
          : 'Speech recognition is not available on this device.';
    }
    VoiceLog.listener('initialize done=$_initialized', detail: null);
    return _initialized;
  }

  /// Pause: stop listening; nothing restarts it until [resumeListening].
  Future<void> pauseListening() async {
    _paused = true;
    await _halt();
    VoiceLog.listener('paused', detail: null);
  }

  Future<void> resumeListening() async {
    _paused = false;
    _wanted = true;
    _hardErrors = 0;
    if (problem.value != null && _initialized) problem.value = null;
    _scheduleStart(const Duration(milliseconds: 150));
  }

  /// Starts (or keeps) listening and delivers text to [onText].
  Future<void> startConversationListening(VoiceTextCallback onText) async {
    _onText = onText;
    _paused = false;
    _wanted = true;
    _scheduleStart(const Duration(milliseconds: 150));
  }

  /// Resumes listening after the app finished speaking.
  Future<void> restartContinuousListening(VoiceTextCallback onText) async {
    _onText = onText;
    _wanted = true;
    if (_paused) return;
    _scheduleStart(const Duration(milliseconds: 200));
  }

  /// Stops listening (for example while the app speaks). Half-heard text is
  /// discarded so it is not handled after the app finishes talking.
  Future<void> stopListening() async {
    _wanted = false;
    await _halt();
    VoiceLog.listener('stopListening', detail: null);
  }

  Future<void> _halt() async {
    _restartTimer?.cancel();
    _settleTimer?.cancel();
    _pending = '';
    listening.value = false;
    final web = _web;
    if (web != null) {
      web.stop();
      _webRunning = false;
      _lastStop = DateTime.now();
      return;
    }
    if (_speech.isListening || _starting) {
      _lastStop = DateTime.now();
      try {
        await _speech.cancel();
      } catch (e) {
        VoiceLog.error('cancel failed', error: e);
      }
    }
  }

  void _scheduleStart(Duration delay) {
    if (!_initialized || _paused || !_wanted) return;
    _restartTimer?.cancel();
    // The browser needs a moment after a session ends before a new one can
    // start; starting too early throws "recognition has already started".
    final sinceStop = DateTime.now().difference(_lastStop);
    const minGap = Duration(milliseconds: 350);
    var wait = delay;
    if (sinceStop < minGap && minGap - sinceStop > wait) {
      wait = minGap - sinceStop;
    }
    if (_hardErrors > 0) {
      wait += Duration(milliseconds: 600 * _hardErrors.clamp(1, 8));
    }
    _restartTimer = Timer(wait, () => unawaited(_start()));
  }

  Future<void> _start() async {
    if (!_initialized || _paused || !_wanted) return;
    final web = _web;
    if (web != null) {
      _consumed = '';
      _pending = '';
      VoiceLog.listener('listen start (browser)', detail: null);
      web.start(''); // language: saved choice or en-IN (see web/speech.js)
      return;
    }
    if (_starting) return;
    if (_speech.isListening) {
      listening.value = true;
      return;
    }
    _starting = true;
    _consumed = '';
    _pending = '';
    try {
      VoiceLog.listener('listen start', detail: null);
      await _speech.listen(
        onResult: _handleResult,
        // The browser ends long sessions by itself; we simply start a new one.
        listenFor: kIsWeb
            ? const Duration(minutes: 10)
            : const Duration(seconds: 55),
        pauseFor: kIsWeb ? null : const Duration(seconds: 5),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          listenMode: ListenMode.dictation,
          autoPunctuation: false,
        ),
      );
      listening.value = true;
      if (problem.value != null) problem.value = null;
    } catch (e, st) {
      VoiceLog.error('listen failed', error: e, stack: st);
      _hardErrors++;
      _lastStop = DateTime.now();
      _scheduleStart(const Duration(milliseconds: 400));
    } finally {
      _starting = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Browser speech (web/speech.js)
  // ---------------------------------------------------------------------------

  void _handleWebEvent(Map<String, dynamic> e) {
    switch (e['type']) {
      case 'start':
        _webRunning = true;
        if (_wanted && !_paused) {
          listening.value = true;
          if (problem.value != null) problem.value = null;
        }
        VoiceLog.listener('browser recogniser started', detail: null);
      case 'sound':
        VoiceLog.listener('sound detected', detail: null);
      case 'result':
        if (!_wanted || _paused) return;
        final text = '${e['text'] ?? ''}'.trim();
        final utt = (e['utt'] as num?)?.toInt() ?? 0;
        if (text.isEmpty || utt <= _deliveredUtt) return;
        _hardErrors = 0;
        if (e['final'] == true) {
          _deliverWeb(text, utt);
        } else {
          _pending = text;
          _pendingUtt = utt;
          VoiceLog.speech('partial', detail: text);
          _onText?.call(text, false);
          _settleTimer?.cancel();
          // Fallback if the browser is slow to mark the phrase as final.
          _settleTimer = Timer(
            _webSettleDelay,
            () => _deliverWeb(_pending, _pendingUtt),
          );
        }
      case 'end':
        _webRunning = false;
        listening.value = false;
        _lastStop = DateTime.now();
        // The browser ended the session by itself: what was heard is final.
        if (_pending.isNotEmpty) _deliverWeb(_pending, _pendingUtt);
      case 'error':
        _handleWebError('${e['error'] ?? ''}');
    }
  }

  void _deliverWeb(String text, int utt) {
    _settleTimer?.cancel();
    _pending = '';
    final phrase = text.trim();
    if (phrase.isEmpty || utt <= _deliveredUtt || !_wanted || _paused) return;
    _deliveredUtt = utt;
    VoiceLog.speech('FINAL', detail: phrase);
    _onText?.call(phrase, true);
  }

  void _handleWebError(String error) {
    VoiceLog.error('speech error (browser)', error: error);
    switch (error) {
      case 'not-allowed':
      case 'service-not-allowed':
        _wanted = false;
        listening.value = false;
        problem.value =
            'The microphone is blocked. Click the lock or microphone icon in the address bar, '
            'allow the microphone, then tap the mic button.';
      case 'insecure-context':
        _wanted = false;
        listening.value = false;
        problem.value =
            'Voice input needs a secure link. Open NeuroLink with an https:// link, '
            'or with localhost on this laptop.';
      case 'audio-capture':
        _hardErrors++;
        problem.value =
            'No microphone was found, or another app is using it. Check the microphone, then tap the mic button.';
      case 'network':
        _hardErrors++;
        problem.value =
            'Voice recognition needs an internet connection. Retrying…';
      case 'unsupported':
        _wanted = false;
        problem.value =
            'Voice input is not available in this browser. Please use Google Chrome or Microsoft Edge.';
      default:
        // no-speech / aborted: normal while listening continuously.
        break;
    }
  }

  void _handleResult(SpeechRecognitionResult result) {
    if (!_wanted || _paused) return;
    final full = result.recognizedWords.trim();
    if (full.isEmpty) return;
    _hardErrors = 0;

    var phrase = full;
    if (_consumed.isNotEmpty) {
      final lowerFull = full.toLowerCase();
      final lowerConsumed = _consumed.toLowerCase();
      if (lowerFull.startsWith(lowerConsumed)) {
        phrase = full.substring(_consumed.length).trim();
      } else if (lowerConsumed.startsWith(lowerFull)) {
        // The engine re-sent text we already handled.
        phrase = '';
      }
    }
    if (phrase.isEmpty) return;

    _pending = phrase;
    if (result.finalResult) {
      _deliverFinal(full);
      return;
    }
    VoiceLog.speech('partial', detail: phrase);
    _onText?.call(phrase, false);
    _settleTimer?.cancel();
    _settleTimer = Timer(_settleDelay, () => _deliverFinal(full));
  }

  /// Hands the pending phrase to the listener as a final result (once).
  void _deliverFinal(String fullTranscript) {
    _settleTimer?.cancel();
    final phrase = _pending.trim();
    _pending = '';
    if (phrase.isEmpty || !_wanted || _paused) return;
    _consumed = fullTranscript;
    VoiceLog.speech('FINAL', detail: phrase);
    _onText?.call(phrase, true);
  }

  void _flushPending() {
    if (_pending.isEmpty) return;
    final full = _consumed.isEmpty ? _pending : '$_consumed $_pending';
    _deliverFinal(full);
  }

  void _handleStatus(String status) {
    VoiceLog.listener(
      'status=$status',
      detail: 'wanted=$_wanted paused=$_paused',
    );
    if (status == SpeechToText.listeningStatus) {
      listening.value = true;
      return;
    }
    if (status == SpeechToText.notListeningStatus ||
        status == SpeechToText.doneStatus) {
      listening.value = false;
      // The session ended (silence, time limit, or the browser stopping it):
      // whatever was heard so far is the finished phrase.
      _flushPending();
      _lastStop = DateTime.now();
      if (_wanted && !_paused) {
        _scheduleStart(const Duration(milliseconds: 250));
      }
    }
  }

  void _handleError(SpeechRecognitionError error) {
    final msg = error.errorMsg.toLowerCase();
    VoiceLog.error(
      'speech error',
      error: '${error.errorMsg} permanent=${error.permanent}',
    );
    listening.value = false;
    _lastStop = DateTime.now();

    if (msg.contains('not-allowed') ||
        msg.contains('not_allowed') ||
        msg.contains('permission') ||
        msg.contains('service-not-allowed') ||
        msg.contains('error_insufficient_permissions')) {
      // Mic blocked: retrying would loop forever.
      _wanted = false;
      problem.value = kIsWeb
          ? 'The microphone is blocked. Click the lock or camera icon in the address bar, allow the microphone, then tap to try again.'
          : 'Microphone permission is off. Allow it in Settings, then tap to try again.';
      return;
    }
    if (msg.contains('audio-capture') || msg.contains('error_audio')) {
      _hardErrors++;
      problem.value =
          'No microphone was found. Check that a microphone is connected.';
    } else if (msg.contains('network') ||
        msg.contains('error_network') ||
        msg.contains('error_server')) {
      _hardErrors++;
      problem.value =
          'Voice recognition needs an internet connection. Retrying…';
    } else if (msg.contains('aborted') ||
        msg.contains('no-speech') ||
        msg.contains('error_no_match') ||
        msg.contains('error_speech_timeout') ||
        msg.contains('error_client') ||
        msg.contains('error_busy')) {
      // Normal while listening continuously: nothing was said, or we restarted.
    } else {
      _hardErrors++;
    }
    _flushPending();
    if (_wanted && !_paused) _scheduleStart(const Duration(milliseconds: 300));
  }
}
