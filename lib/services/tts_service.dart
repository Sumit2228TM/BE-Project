import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'voice_log.dart';

/// App-wide text-to-speech. Use this single instance everywhere: flutter_tts
/// only reports events to the most recently created FlutterTts object.
///
/// [speak] always finishes — when the utterance ends, is cancelled, fails, or
/// (as a safety net) after the time it should have taken — so callers that
/// turn the microphone back on afterwards can never get stuck.
class TtsService {
  final FlutterTts _tts = FlutterTts();
  String _lastSpoken = '';
  bool _initialized = false;
  Completer<void>? _current;
  bool _currentStarted = false;

  /// True while an utterance is being spoken.
  final ValueNotifier<bool> speaking = ValueNotifier<bool>(false);

  String get lastSpoken => _lastSpoken;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await _tts.setLanguage('en-US');
    } catch (e) {
      VoiceLog.error('TTS setLanguage failed', error: e);
    }
    try {
      await _tts.setPitch(1.0);
      // Browsers treat 1.0 as normal speed; Android/iOS engines treat 0.5 as normal.
      await _tts.setSpeechRate(kIsWeb ? 1.0 : 0.5);
      await _tts.setVolume(1.0);
      // We track completion ourselves (see [speak]).
      await _tts.awaitSpeakCompletion(false);
    } catch (e) {
      VoiceLog.error('TTS setup failed', error: e);
    }
    _tts.setStartHandler(() {
      _currentStarted = true;
      speaking.value = true;
    });
    _tts.setCompletionHandler(() {
      VoiceLog.tts('completion', detail: null);
      if (_currentStarted) _finish();
    });
    _tts.setCancelHandler(() {
      if (_currentStarted) _finish();
    });
    _tts.setErrorHandler((msg) {
      VoiceLog.error('TTS error', error: msg);
      final m = '$msg'.toLowerCase();
      // "interrupted"/"canceled" belong to an utterance we stopped on purpose.
      if (m.contains('interrupt') || m.contains('cancel')) return;
      _finish();
    });
  }

  void _finish() {
    speaking.value = false;
    final c = _current;
    _current = null;
    if (c != null && !c.isCompleted) c.complete();
  }

  /// Speaks [text] and completes when it has been spoken.
  Future<void> speak(String text, {bool interrupt = true}) async {
    final content = text.trim();
    if (content.isEmpty) return;
    if (!_initialized) await initialize();
    _lastSpoken = content;
    VoiceLog.tts(
      'speak',
      detail: content.length > 120
          ? '${content.substring(0, 120)}...'
          : content,
    );

    if (interrupt && (_current != null || speaking.value)) {
      await stop();
    } else if (_current != null) {
      await _current!.future;
    }

    final completer = Completer<void>();
    _current = completer;
    _currentStarted = false;
    try {
      await _tts.speak(content);
    } catch (e) {
      VoiceLog.error('TTS speak failed', error: e);
      _finish();
    }
    // Safety net: about 11 characters per second plus a start-up allowance.
    final maxWait = Duration(milliseconds: 2500 + content.length * 90);
    await completer.future.timeout(
      maxWait,
      onTimeout: () {
        VoiceLog.recovery('TTS completion timed out');
        if (identical(_current, completer)) _finish();
      },
    );
  }

  /// Speaks several sentences with a short pause between each.
  Future<void> speakWithPauses(
    List<String> sentences, {
    int pauseMs = 260,
  }) async {
    for (var i = 0; i < sentences.length; i++) {
      final s = sentences[i].trim();
      if (s.isEmpty) continue;
      await speak(s, interrupt: i == 0);
      if (i < sentences.length - 1) {
        await Future<void>.delayed(Duration(milliseconds: pauseMs));
      }
    }
  }

  Future<void> repeatLast() async {
    if (_lastSpoken.isEmpty) return;
    await speak(_lastSpoken);
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
    _finish();
  }
}
