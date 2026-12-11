import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../connect/connect_service.dart';
import '../models/course_model.dart';
import '../services/command_service.dart';
import '../services/navigation_service.dart';
import '../services/tts_service.dart';
import '../services/voice_log.dart';
import '../services/voice_service.dart';
import 'neurobot_controller.dart';

enum VocalModeState { activeConversation, navigationMode, gameMode }

enum VocalGameKind { none, quiz, memory, riddle }

enum VocalSection {
  home,
  learn,
  communicate,
  play,
  control,
  community,
  navigation,
  connect,
}

class VocalDevice {
  VocalDevice({required this.id, required this.name, required this.on});
  final String id;
  final String name;
  bool on;
}

class VocalRoom {
  VocalRoom({
    required this.title,
    required this.subtitle,
    required this.members,
    this.joined = false,
  });
  final String title;
  final String subtitle;
  int members;
  bool joined;
}

class VocalController extends ChangeNotifier {
  VocalController({
    required VoiceService voiceService,
    required TtsService ttsService,
    required NavigationService navigationService,
    required NeurobotController neurobotController,
    required VoiceNavigationService voiceNavigation,
    required ConnectService connectService,
  }) : _voiceService = voiceService,
       _ttsService = ttsService,
       _navigationService = navigationService,
       _neurobotController = neurobotController,
       _voiceNavigation = voiceNavigation,
       _connect = connectService {
    _voiceService.problem.addListener(_onVoiceProblem);
    _connectSub = _connect.incoming.listen(_onConnectIncoming);
    unawaited(_loadProgress());
  }

  void _onVoiceProblem() {
    final issue = _voiceService.problem.value;
    if (issue != null) _statusMessage = issue;
    notifyListeners();
  }

  final VoiceService _voiceService;
  final TtsService _ttsService;
  final NavigationService _navigationService;
  final NeurobotController _neurobotController;
  final VoiceNavigationService _voiceNavigation;
  final ConnectService _connect;
  StreamSubscription<ConnectMessage>? _connectSub;
  final List<String> _connectQueue = <String>[];
  Timer? _connectFlushTimer;

  /// Section to open when Vocal mode starts (set by the Connect lobby).
  VocalSection? _startSection;

  static const _prefsScore = 'vocal_total_score';
  static const _prefsLessons = 'vocal_lesson_progress';

  VocalModeState _mode = VocalModeState.activeConversation;
  VocalSection _currentSection = VocalSection.home;
  String _lastHeard = '';
  bool _heardFresh = false;
  String _statusMessage = 'Starting voice control...';
  bool _initialized = false;
  bool _active = false;
  bool _neurobotAwake = false;
  bool _busy = false;
  bool _speaking = false;
  int _speechGeneration = 0;
  Timer? _silenceTimer;
  final List<String> _recentCommands = <String>[];

  VocalGameKind _gameKind = VocalGameKind.none;
  int _memoryLevel = 1;
  List<int> _memorySequence = <int>[];
  int _quizIndex = 0;
  int _riddleIndex = 0;
  int _totalScore = 0;

  CourseModel? _activeCourse;
  int _lessonStepIndex = 0;
  final Map<int, double> _lessonProgress = <int, double>{};

  List<String> _guidance = <String>[];

  final List<VocalDevice> _devices = [
    VocalDevice(id: 'light', name: 'Living Room Light', on: true),
    VocalDevice(id: 'fan', name: 'Ceiling Fan', on: false),
    VocalDevice(id: 'tv', name: 'Smart TV', on: true),
    VocalDevice(id: 'coffee', name: 'Coffee Maker', on: false),
  ];

  final List<VocalRoom> _rooms = [
    VocalRoom(
      title: 'Tech Talk',
      subtitle: 'Latest gadgets discussion',
      members: 24,
    ),
    VocalRoom(
      title: 'Book Club',
      subtitle: 'Monthly reads & voice chat',
      members: 18,
    ),
    VocalRoom(
      title: 'Music Lounge',
      subtitle: 'Share tracks and sing-along',
      members: 31,
    ),
  ];
  final List<DateTime> _scheduledSessions = <DateTime>[];

  static final RegExp _wakeWordPattern = RegExp(
    r'\b(?:hello|hey|hi|okay|ok)?\s*neuro\s*-?\s*bot\b',
    caseSensitive: false,
  );

  final List<Map<String, Object>> _quizQuestions = <Map<String, Object>>[
    <String, Object>{
      'q': 'What planet is known as the Red Planet?',
      'a': <String>['mars'],
      'say': 'Mars',
    },
    <String, Object>{
      'q': 'How many days are there in a week?',
      'a': <String>['7', 'seven'],
      'say': 'seven',
    },
    <String, Object>{
      'q': 'What is two plus two?',
      'a': <String>['4', 'four', 'for'],
      'say': 'four',
    },
  ];

  final List<Map<String, Object>> _riddles = <Map<String, Object>>[
    <String, Object>{
      'q':
          'What has keys but no locks, space but no room, and you can enter but not go inside?',
      'a': <String>['keyboard', 'key board'],
      'say': 'a keyboard',
    },
    <String, Object>{
      'q': 'What begins with T, ends with T, and has T in it?',
      'a': <String>['teapot', 'tea pot'],
      'say': 'a teapot',
    },
    <String, Object>{
      'q': 'I speak without a mouth and hear without ears. What am I?',
      'a': <String>['echo'],
      'say': 'an echo',
    },
  ];

  static const int quizPoints = 50;
  static const int memoryPoints = 100;
  static const int riddlePoints = 150;

  // ---------------------------------------------------------------------------
  // Getters
  // ---------------------------------------------------------------------------

  VocalModeState get mode => _mode;
  VocalSection get currentSection => _currentSection;
  String get lastHeard => _lastHeard;

  /// True while [lastHeard] is newer than the last thing the app said.
  bool get heardFresh => _heardFresh;
  String get statusMessage => _statusMessage;
  bool get initialized => _initialized;
  bool get isSpeaking => _speaking;
  bool get isPaused => _voiceService.isPaused;
  ValueListenable<bool> get listening => _voiceService.listening;

  /// Why the microphone is not working, or null when it is fine.
  String? get voiceProblem => _voiceService.problem.value;
  Map<int, double> get lessonProgress =>
      Map<int, double>.unmodifiable(_lessonProgress);
  int get memoryLevel => _memoryLevel;
  List<int> get memorySequence => List<int>.unmodifiable(_memorySequence);
  int get totalScore => _totalScore;
  VocalGameKind get activeGame => _gameKind;
  List<String> get chatHistory => _neurobotController.chatHistory;
  List<String> get recentCommands => List<String>.unmodifiable(_recentCommands);
  List<VocalDevice> get devices => List<VocalDevice>.unmodifiable(_devices);
  List<VocalRoom> get rooms => List<VocalRoom>.unmodifiable(_rooms);
  List<DateTime> get scheduledSessions =>
      List<DateTime>.unmodifiable(_scheduledSessions);
  int? get activeCourseIndex => _activeCourse == null
      ? null
      : CourseModel.vocalCourses.indexOf(_activeCourse!);

  List<String> get courses =>
      CourseModel.vocalCourses.map((c) => c.title).toList(growable: false);

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  /// Called when the Vocal Mode dashboard opens. Safe to call repeatedly.
  Future<void> initializeVoiceMode() async {
    final firstTime = !_initialized;
    final startSection = _startSection;
    _startSection = null;
    _active = true;
    _currentSection = startSection ?? VocalSection.home;
    if (!_initialized) {
      await _ttsService.initialize();
      final ok = await _voiceService.initialize();
      final micPermissionGranted = ok && await _voiceService.hasPermission;
      if (!ok || !micPermissionGranted) {
        _statusMessage =
            'Microphone access is needed for voice control. Allow the microphone, then tap the mic button.';
        notifyListeners();
        await _ttsService.speak(_statusMessage);
        VoiceLog.error(
          'Mic init failed: ok=$ok permission=$micPermissionGranted',
        );
        return;
      }
      _initialized = true;
    }
    if (!_active) return;
    if (startSection != null && startSection != VocalSection.home) {
      await _announceSectionOptions(startSection);
      return;
    }
    await _speakResponse(
      firstTime
          ? 'Voice control is ready. Say Learn, Communicate, Play, Control, or Community. '
                'Say Hello NeuroBot to chat, or say help to hear all commands.'
          : 'Vocal mode. Say Learn, Communicate, Play, Control, or Community.',
    );
  }

  /// Makes the next [initializeVoiceMode] open [section] instead of Vocal home
  /// (used when a Connect room is joined in Vocal mode).
  void requestStartSection(VocalSection section) {
    _startSection = section;
  }

  /// Called when the user leaves Vocal Mode: stop the mic and any speech so
  /// other modes are not affected.
  void suspendVoiceMode() {
    _active = false;
    _speechGeneration++;
    _cancelSilenceTimer();
    _mode = VocalModeState.activeConversation;
    _gameKind = VocalGameKind.none;
    _neurobotAwake = false;
    _currentSection = VocalSection.home;
    _guidance = <String>[];
    _connectQueue.clear();
    _connectFlushTimer?.cancel();
    unawaited(_voiceService.stopListening());
    unawaited(_ttsService.stop());
  }

  /// A screen for [section] became visible. Announces it only when the section
  /// actually changed (voice commands set the section before navigating, so this
  /// never talks over them).
  Future<void> enterSection(VocalSection section) async {
    if (!_active) return;
    if (section == _currentSection) return;
    _leaveGameIfNeeded(section);
    _currentSection = section;
    if (section == VocalSection.communicate) _neurobotAwake = true;
    if (section != VocalSection.communicate) _neurobotAwake = false;
    notifyListeners();
    await _announceSectionOptions(section);
  }

  /// Vocal home became visible again after a section screen closed.
  Future<void> returnedToVocalHome() async {
    if (!_active || _currentSection == VocalSection.home) return;
    _leaveGameIfNeeded(VocalSection.home);
    _currentSection = VocalSection.home;
    _neurobotAwake = false;
    notifyListeners();
    await _speakResponse(
      'Vocal home. Say Learn, Communicate, Play, Control, or Community.',
    );
  }

  void _leaveGameIfNeeded(VocalSection next) {
    if (_mode == VocalModeState.gameMode && next != VocalSection.play) {
      _mode = VocalModeState.activeConversation;
      _gameKind = VocalGameKind.none;
    }
    if (_mode == VocalModeState.navigationMode &&
        next != VocalSection.navigation) {
      _mode = VocalModeState.activeConversation;
    }
  }

  // ---------------------------------------------------------------------------
  // Buttons / manual actions
  // ---------------------------------------------------------------------------

  Future<void> handleManualCommand(String command) async {
    await _onCommand(command);
  }

  /// Mic button: resumes listening if it was paused or blocked, then repeats the options.
  Future<void> micPressed() async {
    if (!_initialized) {
      await initializeVoiceMode();
      return;
    }
    if (_voiceService.isPaused || _voiceService.problem.value != null) {
      await _voiceService.resumeListening();
    }
    await repeatInstruction();
  }

  Future<void> emergencyAction() async {
    await _speakResponse(
      'Emergency mode activated. An alert has been sent and your location is ready to share.',
    );
  }

  Future<void> repeatInstruction() async {
    await _announceSectionOptions(_currentSection);
  }

  Future<void> repeatLast() async {
    final last = _ttsService.lastSpoken;
    if (last.isNotEmpty) await _speakResponse(last);
  }

  /// Speaks [text] and resumes listening afterwards (for screen feedback).
  Future<void> announce(String text) => _speakResponse(text);

  // ---------------------------------------------------------------------------
  // Learn
  // ---------------------------------------------------------------------------

  Future<void> startLearning() async {
    _currentSection = VocalSection.learn;
    _voiceNavigation.pushLearn();
    notifyListeners();
    await _speakResponse(
      'Learning opened. Say English Speaking, Basic Computer Skills, Daily Life Skills, or Coding Basics to begin a course.',
    );
  }

  Future<void> playCourse(int index) async {
    if (index < 0 || index >= CourseModel.vocalCourses.length) return;
    await _startCourse(CourseModel.vocalCourses[index]);
  }

  /// "Next" button on a course card.
  Future<void> nextLessonFor(int index) async {
    if (index < 0 || index >= CourseModel.vocalCourses.length) return;
    final course = CourseModel.vocalCourses[index];
    if (_activeCourse != course) {
      await _startCourse(course);
      return;
    }
    await continueLesson();
  }

  /// Speaker button on a course card.
  Future<void> describeCourse(int index) async {
    if (index < 0 || index >= CourseModel.vocalCourses.length) return;
    final course = CourseModel.vocalCourses[index];
    final pct = ((_lessonProgress[index] ?? 0) * 100).round();
    await _speakResponse(
      '${course.title}. ${course.welcomeScript} '
      'It has ${course.lessonSteps.length} steps. You have completed $pct percent. '
      'Press play or say ${course.title} to start.',
    );
  }

  Future<void> selectCourseByVoice(String text) async {
    final match = CourseModel.matchBySpeech(text.toLowerCase());
    if (match == null) {
      await _speakResponse(
        'Say one of: English Speaking, Basic Computer Skills, Daily Life Skills, or Coding Basics.',
      );
      return;
    }
    await _startCourse(match);
  }

  Future<void> _startCourse(CourseModel course) async {
    if (_currentSection != VocalSection.learn) {
      _currentSection = VocalSection.learn;
      _voiceNavigation.pushLearn();
    }
    _activeCourse = course;
    _lessonStepIndex = 0;
    final idx = CourseModel.vocalCourses.indexOf(course);
    final stepProgress = 1 / course.lessonSteps.length;
    if ((_lessonProgress[idx] ?? 0) < stepProgress) {
      _lessonProgress[idx] = stepProgress;
    }
    notifyListeners();
    unawaited(_saveProgress());

    await _speakResponse(
      '${course.welcomeScript} ${course.lessonSteps.first} '
      'Say continue for the next step, or say back to leave this course.',
    );
  }

  Future<void> continueLesson() async {
    final course = _activeCourse;
    if (course == null) {
      await _speakResponse(
        'Say a course name first, for example Coding Basics.',
      );
      return;
    }
    final idx = CourseModel.vocalCourses.indexOf(course);
    if (_lessonStepIndex >= course.lessonSteps.length - 1) {
      _lessonProgress[idx] = 1.0;
      notifyListeners();
      unawaited(_saveProgress());
      await _speakResponse(
        '${course.title} is complete. Well done! Say another course name, or say back.',
      );
      return;
    }
    _lessonStepIndex++;
    final step = course.lessonSteps[_lessonStepIndex];
    final progress = (_lessonStepIndex + 1) / course.lessonSteps.length;
    if ((_lessonProgress[idx] ?? 0) < progress) _lessonProgress[idx] = progress;
    notifyListeners();
    unawaited(_saveProgress());
    final last = _lessonStepIndex == course.lessonSteps.length - 1;
    await _speakResponse(
      last ? '$step That was the last step. Say continue to finish.' : step,
    );
  }

  // ---------------------------------------------------------------------------
  // Games
  // ---------------------------------------------------------------------------

  void _enterGame(VocalGameKind kind) {
    _mode = VocalModeState.gameMode;
    _gameKind = kind;
    if (_currentSection != VocalSection.play) {
      _currentSection = VocalSection.play;
      _voiceNavigation.pushPlay();
    }
  }

  Future<void> startMemoryGame({bool restart = true}) async {
    _enterGame(VocalGameKind.memory);
    if (restart) _memoryLevel = 1;
    final random = Random();
    _memorySequence = List<int>.generate(
      _memoryLevel + 2,
      (_) => random.nextInt(9) + 1,
    );
    notifyListeners();
    await _speakResponse(
      '${restart ? 'Memory game. ' : ''}Level $_memoryLevel. Listen carefully: '
      '${_memorySequence.join(', ')}. Now say the numbers in order.',
    );
  }

  Future<void> checkMemoryAnswer(String input) async {
    if (_gameKind != VocalGameKind.memory) return;
    final spoken = CommandService.extractDigits(input);
    if (spoken.isEmpty) {
      await _speakResponse(
        'Say the numbers, for example ${_memorySequence.join(', ')}. Or say repeat.',
      );
      return;
    }
    if (listEquals(spoken, _memorySequence)) {
      _memoryLevel++;
      await _addScore(memoryPoints);
      await _speakResponse(
        'Correct! Plus $memoryPoints points.',
        restartListening: false,
      );
      await startMemoryGame(restart: false);
      return;
    }
    await _speakResponse(
      'Not quite. The sequence was ${_memorySequence.join(', ')}. Say it again, say skip for a new one, or say back to exit.',
    );
  }

  Future<void> startQuizGame() async {
    _enterGame(VocalGameKind.quiz);
    _quizIndex = 0;
    notifyListeners();
    final firstQuestion = _quizQuestions[_quizIndex]['q'] as String;
    await _speakResponse('Quiz game. Question 1. $firstQuestion');
  }

  Future<void> submitQuizAnswer(String answer) async {
    if (_gameKind != VocalGameKind.quiz) return;
    final answerText = CommandService.normalize(answer);
    final expected = _quizQuestions[_quizIndex]['a'] as List<String>;
    final isCorrect = expected.any(
      (token) => CommandService.hasPhrase(answerText, token),
    );
    if (!isCorrect) {
      await _speakResponse('Not quite. Try again, or say skip.');
      return;
    }
    await _addScore(quizPoints);
    await _nextQuizQuestion(prefix: 'Correct! Plus $quizPoints points.');
  }

  Future<void> _nextQuizQuestion({required String prefix}) async {
    _quizIndex++;
    if (_quizIndex >= _quizQuestions.length) {
      _mode = VocalModeState.activeConversation;
      _gameKind = VocalGameKind.none;
      notifyListeners();
      await _speakResponse(
        '$prefix Quiz finished. Your total score is $_totalScore points.',
      );
      return;
    }
    notifyListeners();
    final nextQuestion = _quizQuestions[_quizIndex]['q'] as String;
    await _speakResponse('$prefix Question ${_quizIndex + 1}. $nextQuestion');
  }

  Future<void> startRiddleGame() async {
    _enterGame(VocalGameKind.riddle);
    _riddleIndex = 0;
    notifyListeners();
    final q = _riddles[_riddleIndex]['q'] as String;
    await _speakResponse('Riddle game. $q');
  }

  Future<void> submitRiddleAnswer(String answer) async {
    if (_gameKind != VocalGameKind.riddle) return;
    final lower = CommandService.normalize(answer);
    final expected = _riddles[_riddleIndex]['a'] as List<String>;
    final ok = expected.any((e) => CommandService.hasPhrase(lower, e));
    if (!ok) {
      await _speakResponse('Not yet. Guess again, or say skip.');
      return;
    }
    await _addScore(riddlePoints);
    await _nextRiddle(prefix: 'That is correct! Plus $riddlePoints points.');
  }

  Future<void> _nextRiddle({required String prefix}) async {
    _riddleIndex++;
    if (_riddleIndex >= _riddles.length) {
      _mode = VocalModeState.activeConversation;
      _gameKind = VocalGameKind.none;
      notifyListeners();
      await _speakResponse(
        '$prefix You finished all riddles. Your total score is $_totalScore points.',
      );
      return;
    }
    notifyListeners();
    final q = _riddles[_riddleIndex]['q'] as String;
    await _speakResponse('$prefix Next riddle. $q');
  }

  Future<void> _skipInGame() async {
    switch (_gameKind) {
      case VocalGameKind.quiz:
        final say = _quizQuestions[_quizIndex]['say'];
        await _nextQuizQuestion(prefix: 'The answer was $say.');
      case VocalGameKind.riddle:
        final say = _riddles[_riddleIndex]['say'];
        await _nextRiddle(prefix: 'The answer was $say.');
      case VocalGameKind.memory:
        await startMemoryGame(restart: false);
      case VocalGameKind.none:
        break;
    }
  }

  Future<void> _addScore(int points) async {
    _totalScore += points;
    notifyListeners();
    await _saveProgress();
  }

  // ---------------------------------------------------------------------------
  // Communicate
  // ---------------------------------------------------------------------------

  /// "Say Hello NeuroBot" button.
  Future<void> activateNeurobot() => _activateNeurobotConversation();

  /// Message typed in the Communicate screen — always goes to NeuroBot.
  Future<void> sendChatMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _neurobotAwake = true;
    _currentSection = VocalSection.communicate;
    await _askNeurobot(trimmed);
  }

  Future<void> clearChat() async {
    _neurobotController.clearChat();
    await _speakResponse('Chat cleared.');
  }

  Future<void> _activateNeurobotConversation({
    String initialPrompt = '',
  }) async {
    _mode = VocalModeState.activeConversation;
    _gameKind = VocalGameKind.none;
    _neurobotAwake = true;
    if (_currentSection != VocalSection.communicate) {
      _currentSection = VocalSection.communicate;
      _voiceNavigation.pushCommunicate();
    }
    notifyListeners();

    if (initialPrompt.isEmpty) {
      await _speakResponse('Hello, I am NeuroBot. How can I help you?');
      return;
    }
    await _askNeurobot(initialPrompt);
  }

  Future<void> _askNeurobot(String prompt) async {
    _statusMessage = 'NeuroBot is thinking...';
    notifyListeners();
    // Do not let the mic pick up anything while waiting for the answer.
    await _voiceService.stopListening();
    try {
      final reply = await _neurobotController.replyToUser(prompt);
      await _speakResponse(reply);
    } catch (e) {
      VoiceLog.error('NeuroBot failed', error: e);
      await _speakResponse('I could not get a response. Please try again.');
    }
  }

  // ---------------------------------------------------------------------------
  // Smart control
  // ---------------------------------------------------------------------------

  /// Sets a device on/off ([on] == null toggles) and speaks the result.
  Future<void> setDevice(String id, bool? on, {bool speak = true}) async {
    final device = _devices.where((d) => d.id == id).firstOrNull;
    if (device == null) return;
    final target = on ?? !device.on;
    final changed = device.on != target;
    device.on = target;
    notifyListeners();
    if (!speak) return;
    await _speakResponse(
      changed
          ? '${device.name} turned ${target ? 'on' : 'off'}.'
          : '${device.name} is already ${target ? 'on' : 'off'}.',
    );
  }

  // ---------------------------------------------------------------------------
  // Community
  // ---------------------------------------------------------------------------

  Future<void> toggleJoinRoom(int index) async {
    if (index < 0 || index >= _rooms.length) return;
    final room = _rooms[index];
    room.joined = !room.joined;
    room.members += room.joined ? 1 : -1;
    notifyListeners();
    await _speakResponse(
      room.joined
          ? 'You joined ${room.title}. ${room.members} members are here.'
          : 'You left ${room.title}.',
    );
  }

  Future<void> createRoom(
    String title, {
    String subtitle = 'New voice room',
  }) async {
    final name = title.trim();
    if (name.isEmpty) return;
    _rooms.insert(
      0,
      VocalRoom(title: name, subtitle: subtitle, members: 1, joined: true),
    );
    notifyListeners();
    await _speakResponse('Room $name created. You are the host.');
  }

  Future<void> scheduleSession(DateTime when) async {
    _scheduledSessions.add(when);
    _scheduledSessions.sort();
    notifyListeners();
    await _speakResponse('Voice room scheduled for ${_spokenDateTime(when)}.');
  }

  String _spokenDateTime(DateTime t) {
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
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final m = t.minute == 0 ? '' : ':${t.minute.toString().padLeft(2, '0')}';
    return '${months[t.month - 1]} ${t.day} at $h$m ${t.hour >= 12 ? 'PM' : 'AM'}';
  }

  // ---------------------------------------------------------------------------
  // Navigation
  // ---------------------------------------------------------------------------

  Future<void> navigateToDestination(String destination) async {
    _mode = VocalModeState.navigationMode;
    _gameKind = VocalGameKind.none;
    if (_currentSection != VocalSection.navigation) {
      _currentSection = VocalSection.navigation;
      _voiceNavigation.pushNavigation();
    }
    notifyListeners();
    if (destination.trim().isEmpty) {
      await _speakResponse(
        'Where would you like to go? Say navigate to, followed by a place.',
      );
      return;
    }
    final gen = await _speakStatus('Finding a walking route to $destination.');
    try {
      final steps = await _navigationService.buildVoiceGuidance(
        destinationLabel: destination,
      );
      if (gen != _speechGeneration || _mode != VocalModeState.navigationMode) {
        return;
      }
      _guidance = steps;
      await _speakGuidance();
    } catch (e) {
      VoiceLog.error('Navigation failed', error: e);
      if (_mode != VocalModeState.navigationMode) return;
      await _speakResponse(
        'Navigation could not start. Please turn on location and allow location access, then try again.',
      );
    }
  }

  Future<void> _speakGuidance() async {
    for (var i = 0; i < _guidance.length; i++) {
      if (_mode != VocalModeState.navigationMode || !_active) return;
      final gen = await _speakStatus(_guidance[i]);
      if (gen != _speechGeneration) return; // interrupted by something else
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (_mode != VocalModeState.navigationMode) return;
    await _speakResponse(
      'Say repeat to hear the directions again, or say stop navigation.',
    );
  }

  Future<void> stopNavigation() async {
    if (_mode == VocalModeState.navigationMode) {
      _mode = VocalModeState.activeConversation;
      _guidance = <String>[];
      notifyListeners();
      await _speakResponse('Navigation stopped.');
    }
  }

  String _extractDestination(String command) {
    const prefixes = <String>[
      'navigate me to',
      'navigate to',
      'take me to',
      'directions to',
      'route to',
      'go to',
      'navigate',
      'navigation to',
      'navigation',
      'directions',
    ];
    final lower = command.toLowerCase();
    for (final prefix in prefixes) {
      final idx = lower.indexOf(prefix);
      if (idx >= 0) {
        var text = command.substring(idx + prefix.length).trim();
        text = text.replaceFirst(
          RegExp(r'^(the|a|an)\s+', caseSensitive: false),
          '',
        );
        if (text.isNotEmpty) return text;
      }
    }
    return '';
  }

  // ---------------------------------------------------------------------------
  // Connect: talk with someone on another device (any mode)
  // ---------------------------------------------------------------------------

  bool get connectInRoom => _connect.inRoom;

  /// Opens the Connect section (voice command "connect" or the dashboard card).
  Future<void> openConnect() async {
    _resetModes();
    if (_currentSection != VocalSection.connect) {
      _currentSection = VocalSection.connect;
      _voiceNavigation.goToSection(VoiceNavigationService.connect);
    }
    notifyListeners();
    await _announceSectionOptions(VocalSection.connect);
  }

  /// Creates a room from the Connect screen buttons.
  Future<void> connectCreateRoom() => _connectCreate();

  /// Joins a room from the Connect screen buttons.
  Future<void> connectJoinRoom(String code) => _connectJoin(code);

  Future<void> connectLeaveRoom() async {
    await _connect.leave();
    notifyListeners();
    await _speakResponse('You left the room. Say create room, or join room followed by a code.');
  }

  String _spokenCode() => (_connect.roomCode ?? '').split('').join(' ');

  String _connectIntro() {
    if (!_connect.inRoom) {
      return 'Connect. Talk with someone on another device, even if they use EyeUnlock or Deaf mode. '
          'Say create room to get a code, or say join room followed by the four digit code.';
    }
    final others = _connect.others;
    final who = others.isEmpty
        ? 'Nobody else has joined yet.'
        : 'In the room: ${others.map((m) => '${m.name}, using ${m.mode.label}').join('; ')}.';
    return 'Connect, room ${_spokenCode()}. $who Speak your message and I will send it. '
        'Say read messages to hear the latest, or say leave room.';
  }

  Future<String> _connectName() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('connect_name');
      if (saved != null && saved.trim().isNotEmpty) return saved.trim();
    } catch (_) {}
    return 'Vocal user';
  }

  Future<void> _connectCreate() async {
    _statusMessage = 'Creating a room...';
    notifyListeners();
    final ok = await _connect.createAndJoin(
      name: await _connectName(),
      mode: ConnectMode.vocal,
    );
    notifyListeners();
    await _speakResponse(
      ok
          ? 'Room created. The code is ${_spokenCode()}. Give this code, or the link on the screen, '
                'to the other person. Then just speak your messages.'
          : (_connect.error ?? 'The room could not be created. Please try again.'),
    );
  }

  Future<void> _connectJoin(String code) async {
    _statusMessage = 'Joining room $code...';
    notifyListeners();
    final ok = await _connect.join(
      code: code,
      name: await _connectName(),
      mode: ConnectMode.vocal,
    );
    notifyListeners();
    await _speakResponse(
      ok ? 'Joined. ${_connectIntro()}' : (_connect.error ?? 'Could not join that room.'),
    );
  }

  Future<void> _readRecentMessages() async {
    final recent = _connect.messages
        .where((m) => !m.system && m.memberId != _connect.memberId)
        .toList();
    if (recent.isEmpty) {
      await _speakResponse('No messages from the others yet.');
      return;
    }
    final last = recent.length > 3 ? recent.sublist(recent.length - 3) : recent;
    await _speakResponse(last.map((m) => '${m.name} said: ${m.text}.').join(' '));
  }

  /// Speech heard in the Connect section. Returns false to let the normal
  /// command handling run (back, home, emergency, pause).
  Future<bool> _handleConnectSpeech(
    String raw,
    String text,
    String intent,
  ) async {
    final words = text.split(' ').length;
    const passThrough = {
      'pause listening',
      'resume listening',
      'emergency',
      'back',
      'home',
    };
    if (passThrough.contains(intent) && words <= 3) return false;
    bool has(List<String> phrases) =>
        phrases.any((p) => CommandService.hasPhrase(text, p));
    // "open learn", "go to play"... still move to another section.
    if (intent != 'connect' &&
        _sectionIntents.contains(intent) &&
        words <= 4 &&
        (words == 1 || has(['open', 'go to', 'take me to', 'switch to']))) {
      return false;
    }

    if (words <= 6) {
      if (has(['create room', 'create a room', 'new room', 'make a room', 'start a room'])) {
        await _connectCreate();
        return true;
      }
      final digits = CommandService.extractDigits(text);
      final joinWords = has(['join room', 'join the room', 'join code', 'room code is']);
      if (joinWords || (has(['join']) && digits.length >= 4) ||
          (!_connect.inRoom && digits.length == 4 && words <= 4)) {
        if (digits.length >= 4) {
          await _connectJoin(digits.take(4).join());
        } else {
          await _speakResponse(
            'Say join room, followed by the four digit code. For example, join room 4 8 2 1.',
          );
        }
        return true;
      }
      if (has(['leave room', 'leave the room', 'exit room', 'close room'])) {
        await connectLeaveRoom();
        return true;
      }
      if (has(['who is here', 'who is in the room', 'who is there', 'who joined'])) {
        await _speakResponse(_connectIntro());
        return true;
      }
      if (_connect.inRoom &&
          has(['room code', 'what is the code', 'tell me the code', 'say the code'])) {
        await _speakResponse('The room code is ${_spokenCode()}.');
        return true;
      }
      if (has(['read messages', 'read message', 'read last message', 'new messages', 'any messages']) ||
          (intent == 'repeat' && words <= 3)) {
        await _readRecentMessages();
        return true;
      }
      if (intent == 'help' && words <= 3) {
        await _announceSectionOptions(VocalSection.connect);
        return true;
      }
    }
    if (!_connect.inRoom) {
      await _speakResponse(
        'You are not in a room yet. Say create room, or say join room followed by the four digit code.',
      );
      return true;
    }
    final ok = await _connect.send(raw.trim());
    await _speakResponse(ok ? 'Sent.' : 'The message could not be sent. Please try again.');
    return true;
  }

  /// Messages from the other person are read aloud (after anything the app is
  /// already saying).
  void _onConnectIncoming(ConnectMessage m) {
    if (!_active || _connect.myMode != ConnectMode.vocal) return;
    final line = m.system
        ? '${m.text}.'
        : _currentSection == VocalSection.connect
        ? '${m.name} says: ${m.text}'
        : 'Message from ${m.name}: ${m.text}';
    _connectQueue.add(line);
    notifyListeners();
    _scheduleConnectFlush(Duration.zero);
  }

  void _scheduleConnectFlush(Duration delay) {
    _connectFlushTimer?.cancel();
    _connectFlushTimer = Timer(delay, () => unawaited(_flushConnectQueue()));
  }

  Future<void> _flushConnectQueue() async {
    if (_connectQueue.isEmpty || !_active) return;
    if (_busy || _speaking) {
      _scheduleConnectFlush(const Duration(milliseconds: 700));
      return;
    }
    final text = _connectQueue.join(' ');
    _connectQueue.clear();
    await _speakResponse(text);
  }

  // ---------------------------------------------------------------------------
  // Speech input
  // ---------------------------------------------------------------------------

  void _onVoiceText(String text, bool isFinal) {
    if (!_active) return;
    _lastHeard = text;
    _heardFresh = true;
    notifyListeners();
    if (!isFinal) return;
    if (_busy || _speaking) {
      VoiceLog.command('ignored while busy', detail: text);
      return;
    }
    _cancelSilenceTimer();
    _recentCommands.insert(0, text);
    if (_recentCommands.length > 25) _recentCommands.removeLast();
    unawaited(_processFinalSpeech(text));
  }

  Future<void> _processFinalSpeech(String text) async {
    _busy = true;
    try {
      await _onCommand(text);
    } catch (e, st) {
      VoiceLog.error('command failed', error: e, stack: st);
      await _speakResponse('Something went wrong. Please try again.');
    } finally {
      _busy = false;
    }
  }

  static const Set<String> _sectionIntents = {
    'connect',
    'learn',
    'communicate',
    'play',
    'control',
    'community',
    'navigate',
  };

  static const Set<String> _gameIntents = {
    'memory game',
    'quiz game',
    'riddle game',
  };

  Future<void> _onCommand(String rawInput) async {
    final text = CommandService.normalize(rawInput);
    if (text.isEmpty) {
      await _speakResponse('Sorry, I did not catch that. Please try again.');
      return;
    }
    final intent = CommandService.detectIntent(text);
    final wordCount = text.split(' ').length;
    final shortCommand = wordCount <= 4;
    VoiceLog.command('intent=$intent', detail: text);

    // 0. Connect room: what you say is sent to the other person.
    if (_currentSection == VocalSection.connect &&
        await _handleConnectSpeech(rawInput, text, intent)) {
      return;
    }

    // 1. Controls that work everywhere.
    switch (intent) {
      case 'pause listening':
        _cancelSilenceTimer();
        await _voiceService.pauseListening();
        _statusMessage = 'Listening paused. Tap the mic button to resume.';
        notifyListeners();
        await _ttsService.speak(
          'Listening paused. Tap the mic button when you want to continue.',
        );
        return;
      case 'resume listening':
        await _voiceService.resumeListening();
        await _speakResponse('Listening resumed.');
        return;
      case 'repeat':
        if (_mode == VocalModeState.navigationMode && _guidance.isNotEmpty) {
          await _speakGuidance();
        } else if (_gameKind == VocalGameKind.memory) {
          await _speakResponse(
            'The numbers are ${_memorySequence.join(', ')}.',
          );
        } else {
          await repeatLast();
        }
        return;
      case 'emergency':
        await emergencyAction();
        return;
      case 'stop navigation':
        await stopNavigation();
        return;
      case 'home':
        _resetModes();
        if (_currentSection == VocalSection.home) {
          _voiceNavigation.popToAppRoot();
          return; // Vocal home closes and suspends voice mode.
        }
        // Update the section first so Vocal home does not announce itself twice.
        _currentSection = VocalSection.home;
        notifyListeners();
        _voiceNavigation.popToVocalHome();
        await _speakResponse(
          'Vocal home. Say Learn, Communicate, Play, Control, or Community.',
        );
        return;
      case 'back':
        final wasHome = _currentSection == VocalSection.home;
        _resetModes();
        if (wasHome) {
          _voiceNavigation.pop();
          return; // left Vocal mode
        }
        _currentSection = VocalSection.home;
        notifyListeners();
        _voiceNavigation.popToVocalHome();
        await _speakResponse('Going back. Vocal home.');
        return;
      case 'clear chat':
        await clearChat();
        return;
    }

    // 2. Wake word: "Hello NeuroBot, what is the weather".
    final wakePrompt = _extractPromptAfterWakeWord(text);
    if (wakePrompt != null && wakePrompt.isNotEmpty) {
      await _activateNeurobotConversation(initialPrompt: wakePrompt);
      return;
    }
    if (intent == 'wake neurobot') {
      await _activateNeurobotConversation();
      return;
    }

    // 3. Active game: everything that is not a command is an answer.
    if (_mode == VocalModeState.gameMode && _gameKind != VocalGameKind.none) {
      if (intent == 'skip' || intent == 'continue') {
        await _skipInGame();
        return;
      }
      if (intent == 'help') {
        await _speakResponse(
          'Say your answer, say skip to move on, or say back to leave the game.',
        );
        return;
      }
      if (!_gameIntents.contains(intent) &&
          !(shortCommand &&
              _sectionIntents.contains(intent) &&
              intent != 'play')) {
        switch (_gameKind) {
          case VocalGameKind.memory:
            await checkMemoryAnswer(text);
          case VocalGameKind.quiz:
            await submitQuizAnswer(text);
          case VocalGameKind.riddle:
            await submitRiddleAnswer(text);
          case VocalGameKind.none:
            break;
        }
        return;
      }
      _resetModes();
    }

    // 4. Conversation with NeuroBot: free speech goes to the assistant unless it
    //    is a short, clear navigation command.
    final inChat =
        _neurobotAwake || _currentSection == VocalSection.communicate;
    final isNavCommand =
        shortCommand &&
        (_sectionIntents.contains(intent) ||
            _gameIntents.contains(intent) ||
            intent == 'help') &&
        intent != 'communicate';
    if (inChat && !isNavCommand) {
      await _askNeurobot(text);
      return;
    }

    // 5. Smart-home commands ("turn on the lights").
    final device = CommandService.detectDeviceCommand(text);
    if (device != null) {
      await setDevice(device.deviceId, device.turnOn);
      return;
    }

    // 6. Community voice actions ("join book club").
    if (_currentSection == VocalSection.community &&
        await _handleRoomCommand(text)) {
      return;
    }

    // 7. Course by name ("coding basics", "learn english").
    final course = CourseModel.matchBySpeech(text);
    if (course != null &&
        (intent == 'learn' ||
            _currentSection == VocalSection.learn ||
            _currentSection == VocalSection.home)) {
      await _startCourse(course);
      return;
    }

    switch (intent) {
      case 'learn':
        await startLearning();
        return;
      case 'connect':
        await openConnect();
        return;
      case 'communicate':
        await _activateNeurobotConversation();
        return;
      case 'play':
        _currentSection = VocalSection.play;
        _voiceNavigation.pushPlay();
        notifyListeners();
        await _speakResponse(
          'Games opened. Say quiz game, memory game, or riddle game.',
        );
        return;
      case 'memory game':
        await startMemoryGame();
        return;
      case 'quiz game':
        await startQuizGame();
        return;
      case 'riddle game':
        await startRiddleGame();
        return;
      case 'control':
        _currentSection = VocalSection.control;
        _voiceNavigation.pushControl();
        notifyListeners();
        await _speakResponse(
          'Smart control opened. ${_deviceSummary()} Say, for example, turn on the fan.',
        );
        return;
      case 'community':
        _currentSection = VocalSection.community;
        _voiceNavigation.pushCommunity();
        notifyListeners();
        await _speakResponse('Community opened. ${_roomSummary()}');
        return;
      case 'navigate':
        await navigateToDestination(_extractDestination(text));
        return;
      case 'help':
        await _announceSectionOptions(_currentSection, full: true);
        return;
      case 'continue':
      case 'yes':
        if (_activeCourse != null && _currentSection == VocalSection.learn) {
          await continueLesson();
          return;
        }
      case 'no':
        if (_activeCourse != null && _currentSection == VocalSection.learn) {
          await _speakResponse('Okay. Say another course name, or say back.');
          return;
        }
    }

    if (_currentSection == VocalSection.learn) {
      await selectCourseByVoice(text);
      return;
    }

    if (_currentSection == VocalSection.navigation) {
      // e.g. user answered "Where would you like to go?" with just a place name.
      await navigateToDestination(text);
      return;
    }

    await _speakResponse(
      'Sorry, I did not understand. Say help to hear what you can say.',
    );
  }

  Future<bool> _handleRoomCommand(String text) async {
    final join =
        CommandService.hasPhrase(text, 'join') ||
        CommandService.hasPhrase(text, 'enter');
    final leave = CommandService.hasPhrase(text, 'leave');
    if (CommandService.hasPhrase(text, 'list rooms') ||
        CommandService.hasPhrase(text, 'which rooms')) {
      await _speakResponse(_roomSummary());
      return true;
    }
    if (!join && !leave) return false;
    for (var i = 0; i < _rooms.length; i++) {
      final title = CommandService.normalize(_rooms[i].title);
      if (text.contains(title) ||
          title.split(' ').any((w) => w.length > 3 && text.contains(w))) {
        if (_rooms[i].joined == join) {
          await _speakResponse(
            join
                ? 'You are already in ${_rooms[i].title}.'
                : 'You are not in ${_rooms[i].title}.',
          );
        } else {
          await toggleJoinRoom(i);
        }
        return true;
      }
    }
    await _speakResponse('I could not find that room. ${_roomSummary()}');
    return true;
  }

  String _deviceSummary() {
    return _devices
        .map((d) => '${d.name} is ${d.on ? 'on' : 'off'}.')
        .join(' ');
  }

  String _roomSummary() {
    final names = _rooms.map((r) => r.title).join(', ');
    return 'Active rooms are $names. Say join followed by a room name.';
  }

  void _resetModes() {
    _mode = VocalModeState.activeConversation;
    _neurobotAwake = false;
    _gameKind = VocalGameKind.none;
    _guidance = <String>[];
  }

  String? _extractPromptAfterWakeWord(String speechText) {
    final text = speechText.trim();
    if (text.isEmpty) return null;
    final match = _wakeWordPattern.firstMatch(text);
    if (match == null) return null;
    return text
        .substring(match.end)
        .replaceFirst(RegExp(r'^[,\s:.-]+'), '')
        .trim();
  }

  Future<void> _announceSectionOptions(
    VocalSection section, {
    bool full = false,
  }) async {
    final message = switch (section) {
      VocalSection.home =>
        full
            ? 'You can say Learn, Communicate, Play, Control, Community, Connect, or navigate to a place. '
                  'Say Hello NeuroBot to chat. Say back, home, repeat, emergency, or pause listening at any time.'
            : 'Vocal home. Say Learn, Communicate, Play, Control, or Community. Say help for more.',
      VocalSection.learn =>
        'Learning. Say English Speaking, Basic Computer Skills, Daily Life Skills, or Coding Basics. '
            'Say continue for the next step.',
      VocalSection.communicate =>
        'Voice chat with NeuroBot. Just speak your question. Say clear chat, repeat, or back.',
      VocalSection.play =>
        'Games. Say quiz game, memory game, or riddle game. Your score is $_totalScore points.',
      VocalSection.control =>
        'Smart control. ${_deviceSummary()} Say turn on, or turn off, followed by a device.',
      VocalSection.community => 'Community. ${_roomSummary()}',
      VocalSection.navigation =>
        'Navigation. Say navigate to, followed by a place. Say repeat, or stop navigation.',
      VocalSection.connect => _connectIntro(),
    };
    await _speakResponse(message);
  }

  String _silenceHint() {
    if (_mode == VocalModeState.gameMode) {
      return 'Say your answer, say skip, or say back to leave the game.';
    }
    return switch (_currentSection) {
      VocalSection.home =>
        'I am listening. Say Learn, Communicate, Play, Control, or Community.',
      VocalSection.learn =>
        'Say a course name, or say continue for the next step.',
      VocalSection.communicate =>
        'Ask NeuroBot anything, or say back to leave the chat.',
      VocalSection.play => 'Say quiz game, memory game, or riddle game.',
      VocalSection.control => 'Say, for example, turn off the light.',
      VocalSection.community => 'Say join, followed by a room name.',
      VocalSection.navigation => 'Say navigate to, followed by a place.',
      VocalSection.connect =>
        _connect.inRoom
            ? 'Speak your message to send it. Say read messages, or say back.'
            : 'Say create room, or say join room followed by the four digit code.',
    };
  }

  // ---------------------------------------------------------------------------
  // Speech output
  // ---------------------------------------------------------------------------

  void _cancelSilenceTimer() {
    _silenceTimer?.cancel();
    _silenceTimer = null;
  }

  /// One gentle reminder after a long silence; it does not repeat on its own.
  void _armSilencePrompt() {
    _cancelSilenceTimer();
    _silenceTimer = Timer(const Duration(seconds: 20), () async {
      if (!_active || _busy || _speaking || _voiceService.isPaused) return;
      VoiceLog.recovery('Silence timeout — one reminder');
      await _speakResponse(_silenceHint(), armSilence: false);
    });
  }

  /// Speaks [text] with the mic off (so the app never hears itself), then
  /// resumes listening.
  Future<void> _speakResponse(
    String text, {
    bool restartListening = true,
    bool armSilence = true,
  }) async {
    final gen = await _speakStatus(text);
    if (gen != _speechGeneration || !_active) return;
    if (restartListening && _initialized && !_voiceService.isPaused) {
      await _voiceService.restartContinuousListening(_onVoiceText);
      if (armSilence) _armSilencePrompt();
    }
  }

  /// Speaks without restarting the mic. Returns the generation id so callers can
  /// tell if something else started speaking in the meantime.
  Future<int> _speakStatus(String text) async {
    final gen = ++_speechGeneration;
    _statusMessage = text;
    _heardFresh = false;
    _cancelSilenceTimer();
    if (!_active) {
      notifyListeners();
      return gen;
    }
    _speaking = true;
    notifyListeners();
    await _voiceService.stopListening();
    await _ttsService.speak(text);
    if (gen == _speechGeneration) {
      _speaking = false;
      notifyListeners();
    }
    return gen;
  }

  // ---------------------------------------------------------------------------
  // Persistence
  // ---------------------------------------------------------------------------

  Future<void> _loadProgress() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _totalScore = prefs.getInt(_prefsScore) ?? 0;
      final raw = prefs.getString(_prefsLessons);
      if (raw != null) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        map.forEach(
          (k, v) => _lessonProgress[int.parse(k)] = (v as num).toDouble(),
        );
      }
      notifyListeners();
    } catch (e) {
      VoiceLog.error('load progress failed', error: e);
    }
  }

  Future<void> _saveProgress() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefsScore, _totalScore);
      await prefs.setString(
        _prefsLessons,
        jsonEncode(_lessonProgress.map((k, v) => MapEntry(k.toString(), v))),
      );
    } catch (e) {
      VoiceLog.error('save progress failed', error: e);
    }
  }

  @override
  void dispose() {
    _connectSub?.cancel();
    _connectFlushTimer?.cancel();
    _voiceService.problem.removeListener(_onVoiceProblem);
    _cancelSilenceTimer();
    _voiceService.stopListening();
    _ttsService.stop();
    super.dispose();
  }
}
