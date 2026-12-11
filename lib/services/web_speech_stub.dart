/// Browser speech recognition is only used on the web; other platforms use
/// the speech_to_text plugin (see VoiceService).
class WebSpeechEngine {
  static WebSpeechEngine? create() => null;

  set onEvent(void Function(Map<String, dynamic> event)? handler) {}
  void start(String language) {}
  void stop() {}
}
