import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'voice_log.dart';

/// NeuroBot / Gemini integration.
///
/// Configure at build/run time:
///   flutter run --dart-define=NEUROBOT_API_KEY=your_key
///   (optional) --dart-define=NEUROBOT_MODEL=gemini-2.5-flash
class AiService {
  AiService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const String _apiKey = String.fromEnvironment('NEUROBOT_API_KEY');

  /// `gemini-flash-latest` always points at Google's current Flash model, so the
  /// app keeps working when older model versions are retired.
  static const String _model = String.fromEnvironment(
    'NEUROBOT_MODEL',
    defaultValue: 'gemini-flash-latest',
  );

  static const String _systemPrompt =
      'You are NeuroBot, a friendly assistant inside the NeuroLink accessibility app. '
      'Many users are blind, deaf or have limited mobility. Answer clearly and briefly '
      '(two to four short sentences unless asked for more). Use plain text only: '
      'no markdown, bullet symbols, emojis or tables, because replies may be read aloud.';

  static const Duration _timeout = Duration(seconds: 25);

  bool get hasValidApiKey => _apiKey.trim().isNotEmpty;

  Future<String> sendMessageToAI(String message) {
    return sendWithHistory(message, const <Map<String, String>>[]);
  }

  /// [history] entries: `{'role': 'user'|'model', 'text': '...'}` — earlier turns for context.
  Future<String> sendWithHistory(
    String message,
    List<Map<String, String>> history,
  ) async {
    final trimmed = message.trim();
    if (trimmed.isEmpty) {
      return 'Please say something and I will help you.';
    }

    final local = _localAnswer(trimmed);
    if (!hasValidApiKey) {
      VoiceLog.ai('No API key configured', detail: 'NEUROBOT_API_KEY empty');
      return local ??
          'NeuroBot is not connected to the internet assistant yet. '
              'An API key has to be added when the app is built. '
              'I can still tell you the time or the date.';
    }

    final contents = <Map<String, dynamic>>[];
    for (final h in history) {
      final text = h['text'] ?? '';
      if (text.isEmpty) continue;
      contents.add({
        'role': h['role'] == 'model' ? 'model' : 'user',
        'parts': [
          {'text': text},
        ],
      });
    }
    contents.add({
      'role': 'user',
      'parts': [
        {'text': trimmed},
      ],
    });

    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$_model:generateContent',
    );
    try {
      VoiceLog.ai(
        'POST generateContent',
        detail: 'model=$_model historyLen=${history.length}',
      );
      final response = await _client
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/json',
              'x-goog-api-key': _apiKey,
            },
            body: jsonEncode({
              'systemInstruction': {
                'parts': [
                  {'text': _systemPrompt},
                ],
              },
              'contents': contents,
              'generationConfig': {'temperature': 0.7, 'maxOutputTokens': 400},
            }),
          )
          .timeout(_timeout);

      VoiceLog.ai('response status=${response.statusCode}', detail: null);

      if (response.statusCode == 400 ||
          response.statusCode == 401 ||
          response.statusCode == 403) {
        return 'The NeuroBot API key was rejected. Please check the key and try again.';
      }
      if (response.statusCode == 404) {
        return 'The NeuroBot model is unavailable. Please update the model setting.';
      }
      if (response.statusCode == 429) {
        return 'NeuroBot is busy right now. Please wait a moment and try again.';
      }
      if (response.statusCode != 200) {
        return local ??
            'NeuroBot could not answer right now. Please try again.';
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final parts =
          data['candidates']?[0]?['content']?['parts'] as List<dynamic>?;
      final reply =
          parts
              ?.map(
                (p) => (p as Map<String, dynamic>)['text']?.toString() ?? '',
              )
              .join(' ')
              .trim() ??
          '';
      if (reply.isEmpty) {
        VoiceLog.ai('Empty candidate text', detail: null);
        return local ??
            'I am not sure how to answer that. Could you rephrase it?';
      }
      return _cleanForSpeech(reply);
    } on TimeoutException {
      return 'NeuroBot took too long to answer. Please check your connection and try again.';
    } catch (e, st) {
      VoiceLog.error('AI request failed', error: e, stack: st);
      return local ??
          'I could not reach NeuroBot. Please check your internet connection.';
    }
  }

  /// Answers that need no network.
  String? _localAnswer(String prompt) {
    final lower = prompt.toLowerCase();
    final now = DateTime.now();
    if (RegExp(
      r"\b(what time|what's the time|the time now|current time|tell me the time)\b",
    ).hasMatch(lower)) {
      final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
      return 'It is $h:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}.';
    }
    if (RegExp(
      r"\b(what is the date|what's the date|today's date|what day is it|what is today|date today)\b",
    ).hasMatch(lower)) {
      const months = [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ];
      const days = [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
      return 'Today is ${days[now.weekday - 1]}, ${months[now.month - 1]} ${now.day}, ${now.year}.';
    }
    return null;
  }

  /// Strips markdown so text-to-speech does not read out symbols.
  static String _cleanForSpeech(String text) {
    return text
        .replaceAll(RegExp(r'\*\*|__|`|#+\s?'), '')
        .replaceAll(RegExp(r'^\s*[-*•]\s+', multiLine: true), '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }
}
