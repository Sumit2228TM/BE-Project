import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('window.nlSpeechStart')
external JSPromise<JSAny?> _start(JSString language);

@JS('window.nlSpeechStop')
external void _stop();

@JS('window.nlSpeechSupported')
external JSBoolean _supported();

@JS('window.addEventListener')
external void _addEventListener(JSString type, JSFunction listener);

/// Thin bridge to web/speech.js (the browser's Web Speech API).
class WebSpeechEngine {
  WebSpeechEngine._() {
    _addEventListener(
      'NlSpeech'.toJS,
      ((JSObject event) {
        final detail = event.getProperty('detail'.toJS);
        if (!detail.isA<JSString>()) return;
        try {
          final data = jsonDecode((detail as JSString).toDart);
          if (data is Map<String, dynamic>) _onEvent?.call(data);
        } catch (_) {}
      }).toJS,
    );
  }

  /// Null when speech.js did not load or the browser has no speech recognition
  /// (then the caller falls back to the speech_to_text plugin).
  static WebSpeechEngine? create() {
    try {
      if (!globalContext.has('nlSpeechSupported')) return null;
      if (!_supported().toDart) return null;
      return WebSpeechEngine._();
    } catch (_) {
      return null;
    }
  }

  void Function(Map<String, dynamic> event)? _onEvent;

  set onEvent(void Function(Map<String, dynamic> event)? handler) =>
      _onEvent = handler;

  void start(String language) {
    try {
      _start(language.toJS);
    } catch (_) {}
  }

  void stop() {
    try {
      _stop();
    } catch (_) {}
  }
}
