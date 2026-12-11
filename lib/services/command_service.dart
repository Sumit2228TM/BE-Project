import 'voice_log.dart';

/// A parsed smart-home voice command, e.g. "turn on the lights".
class DeviceCommand {
  const DeviceCommand(this.deviceId, this.turnOn);

  /// One of [CommandService.deviceIds].
  final String deviceId;

  /// `true` = on, `false` = off, `null` = toggle.
  final bool? turnOn;
}

/// Keyword / phrase intent recognition for Vocal Mode.
///
/// Matching is done on whole words so that e.g. "feedback" does not trigger
/// "back" and "display" does not trigger "play".
class CommandService {
  static const String unrecognized = 'unrecognized';

  static const List<String> deviceIds = ['light', 'fan', 'tv', 'coffee'];

  static const Map<String, List<String>> _deviceWords = {
    'light': ['light', 'lights', 'lamp', 'bulb'],
    'fan': ['fan', 'ceiling fan'],
    'tv': ['tv', 't v', 'television', 'smart tv'],
    'coffee': ['coffee', 'coffee maker', 'coffee machine'],
  };

  static final RegExp _wakeWord = RegExp(
    r'\b(?:hello|hey|hi|okay|ok)?\s*neuro\s*-?\s*bot\b',
  );

  /// Returns a normalized intent token: learn, communicate, play, control, community,
  /// back, home, navigate, stop navigation, wake neurobot, help, continue, yes, no,
  /// memory game, quiz game, riddle game, repeat, emergency, clear chat,
  /// pause listening, resume listening, skip.
  ///
  /// When nothing matches, the normalized input itself is returned so callers can
  /// treat it as free text (game answers, course names, chat prompts).
  static String detectIntent(String raw) {
    final text = normalize(raw);
    if (text.isEmpty) return unrecognized;

    if (_hasAny(text, [
      'stop navigation',
      'cancel navigation',
      'end navigation',
      'stop navigating',
    ])) {
      return 'stop navigation';
    }
    if (_hasAny(text, [
      'memory game',
      'start memory',
      'play memory',
      'memory',
    ])) {
      return 'memory game';
    }
    if (_hasAny(text, [
      'quiz game',
      'start quiz',
      'play quiz',
      'quiz',
      'trivia',
    ])) {
      return 'quiz game';
    }
    if (_hasAny(text, ['riddle game', 'riddle', 'riddles', 'play riddle'])) {
      return 'riddle game';
    }
    if (_hasAny(text, [
      'clear chat',
      'clear conversation',
      'reset chat',
      'delete chat',
    ])) {
      return 'clear chat';
    }
    if (_hasAny(text, [
      'repeat',
      'say again',
      'say that again',
      'repeat that',
    ])) {
      return 'repeat';
    }
    if (_hasAny(text, ['emergency', 'sos', 'help me emergency'])) {
      return 'emergency';
    }
    if (_hasAny(text, [
      'pause listening',
      'stop listening',
      'mute mic',
      'mute microphone',
    ])) {
      return 'pause listening';
    }
    if (_hasAny(text, [
      'resume listening',
      'start listening',
      'listen again',
      'unmute',
    ])) {
      return 'resume listening';
    }

    if (_wakeWord.hasMatch(text)) {
      return 'wake neurobot';
    }

    if (_hasAny(text, ['home', 'main menu', 'go home', 'vocal home'])) {
      return 'home';
    }
    if (_hasAny(text, ['back', 'go back', 'previous', 'last screen', 'exit'])) {
      return 'back';
    }
    if (_hasAny(text, [
      'connect',
      'connect mode',
      'talk to friend',
      'talk to a friend',
      'talk to my friend',
      'friend chat',
      'talk to someone',
    ])) {
      return 'connect';
    }
    if (_hasAny(text, [
      'learn',
      'learning',
      'lesson',
      'lessons',
      'course',
      'courses',
      'study',
    ])) {
      return 'learn';
    }
    if (_hasAny(text, [
      'communicate',
      'communication',
      'chat',
      'talk',
      'voice chat',
    ])) {
      return 'communicate';
    }
    if (_hasAny(text, ['play', 'games', 'game'])) {
      return 'play';
    }
    if (_hasAny(text, [
      'control',
      'smart control',
      'iot',
      'devices',
      'smart home',
    ])) {
      return 'control';
    }
    if (_hasAny(text, ['community', 'rooms', 'voice rooms'])) {
      return 'community';
    }
    if (_hasAny(text, [
      'navigate',
      'navigation',
      'directions',
      'take me to',
      'route to',
      'go to',
    ])) {
      return 'navigate';
    }
    if (_hasAny(text, ['help', 'options', 'what can i say', 'commands'])) {
      return 'help';
    }
    if (_hasAny(text, ['skip', 'next question', 'next riddle', 'give up'])) {
      return 'skip';
    }
    if (_hasAny(text, [
      'continue',
      'next step',
      'next lesson',
      'keep going',
      'next',
    ])) {
      return 'continue';
    }
    if (text.length < 20 &&
        _hasAny(text, ['yes', 'yeah', 'yep', 'sure', 'ok', 'okay'])) {
      return 'yes';
    }
    if (text.length < 20 && _hasAny(text, ['no', 'nope', 'not now', 'stop'])) {
      return 'no';
    }

    VoiceLog.command(
      'No primary intent matched, treating as free text',
      detail: text,
    );
    return text;
  }

  /// Parses "turn on the lights", "switch off TV", "start the fan", "stop coffee maker".
  static DeviceCommand? detectDeviceCommand(String raw) {
    final text = normalize(raw);
    if (text.isEmpty) return null;
    String? device;
    for (final entry in _deviceWords.entries) {
      if (_hasAny(text, entry.value)) {
        device = entry.key;
        break;
      }
    }
    if (device == null) return null;

    final on = _hasAny(text, ['on', 'start', 'open', 'enable', 'activate']);
    final off = _hasAny(text, [
      'off',
      'stop',
      'shut',
      'close',
      'disable',
      'deactivate',
    ]);
    final toggle = _hasAny(text, ['toggle', 'switch']);
    if (on && !off) return DeviceCommand(device, true);
    if (off && !on) return DeviceCommand(device, false);
    if (toggle) return DeviceCommand(device, null);
    return null;
  }

  /// Extracts digits from spoken text, accepting both "3 5 7" and "three five seven".
  static List<int> extractDigits(String raw) {
    const words = <String, int>{
      'zero': 0,
      'oh': 0,
      'one': 1,
      'won': 1,
      'two': 2,
      'to': 2,
      'too': 2,
      'three': 3,
      'tree': 3,
      'four': 4,
      'for': 4,
      'five': 5,
      'six': 6,
      'seven': 7,
      'eight': 8,
      'ate': 8,
      'nine': 9,
    };
    final out = <int>[];
    for (final token in normalize(raw).split(' ')) {
      if (token.isEmpty) continue;
      if (RegExp(r'^\d+$').hasMatch(token)) {
        out.addAll(token.split('').map(int.parse));
      } else if (words.containsKey(token)) {
        out.add(words[token]!);
      }
    }
    return out;
  }

  /// Lower-cases, strips punctuation and collapses whitespace.
  static String normalize(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r"[^a-z0-9\s']"), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// True when [text] contains [phrase] as whole word(s).
  static bool hasPhrase(String text, String phrase) {
    return RegExp('(^|\\s)${RegExp.escape(phrase)}(\\s|\$)').hasMatch(text);
  }

  static bool _hasAny(String text, List<String> phrases) {
    for (final p in phrases) {
      if (hasPhrase(text, p)) return true;
    }
    return false;
  }
}
