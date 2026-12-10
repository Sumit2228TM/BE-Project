import 'package:flutter/foundation.dart';

import '../services/ai_service.dart';
import '../services/tts_service.dart';
import '../services/voice_log.dart';

class NeurobotController extends ChangeNotifier {
  NeurobotController({
    required AiService aiService,
    required TtsService ttsService,
  }) : _aiService = aiService,
       _ttsService = ttsService;

  final AiService _aiService;
  final TtsService _ttsService;
  final List<String> _chatHistory = <String>[];
  String _lastReply = '';
  bool _thinking = false;

  List<String> get chatHistory => List<String>.unmodifiable(_chatHistory);
  String get lastReply => _lastReply;

  /// True while waiting for NeuroBot's answer (drives the typing indicator).
  bool get isThinking => _thinking;

  void clearChat() {
    _chatHistory.clear();
    _lastReply = '';
    VoiceLog.ai('chat cleared', detail: null);
    notifyListeners();
  }

  List<Map<String, String>> _historyForApi() {
    final out = <Map<String, String>>[];
    for (final line in _chatHistory) {
      if (line.startsWith('User: ')) {
        out.add({'role': 'user', 'text': line.replaceFirst('User: ', '')});
      } else if (line.startsWith('NeuroBot: ')) {
        out.add({'role': 'model', 'text': line.replaceFirst('NeuroBot: ', '')});
      }
    }
    if (out.length > 12) {
      return out.sublist(out.length - 12);
    }
    return out;
  }

  Future<String> replyToUser(
    String userText, {
    bool speakResponse = false,
  }) async {
    final trimmed = userText.trim();
    if (trimmed.isEmpty) return '';
    VoiceLog.ai('user prompt', detail: trimmed);

    final priorTurns = _historyForApi();
    // Show the user's message immediately, then the typing indicator.
    _chatHistory.add('User: $trimmed');
    _thinking = true;
    notifyListeners();

    String reply;
    try {
      reply = await _aiService.sendWithHistory(trimmed, priorTurns);
    } finally {
      _thinking = false;
    }
    _chatHistory.add('NeuroBot: $reply');
    _lastReply = reply;
    notifyListeners();

    if (speakResponse) {
      await _ttsService.speak(reply);
    }
    return reply;
  }
}
