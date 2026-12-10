import 'package:flutter/foundation.dart';

import '../../services/ai_service.dart';
import '../models/deaf_ui_models.dart';
import '../services/deaf_ui_data_service.dart';

class DeafUiController extends ChangeNotifier {
  DeafUiController(this._service, {AiService? aiService})
    : _ai = aiService ?? AiService();

  final DeafUiDataService _service;
  final AiService _ai;

  bool loading = true;
  String? error;
  List<CourseItem> courses = [];
  List<VideoItem> videos = [];
  List<ChatItem> chat = [];
  List<ChatItem> aiChat = [];
  List<GameItem> games = [];
  GameStats gameStats = GameStats();
  List<RoomItem> rooms = [];
  List<DeviceItem> devices = [];
  UserProfile profile = UserProfile(name: '', email: '', phone: '');

  /// Communicate tab: false = text chat, true = AI assistant.
  bool aiMode = false;
  bool aiThinking = false;

  bool _disposed = false;

  Future<void> initialize() async {
    loading = true;
    error = null;
    _notify();
    try {
      courses = await _service.loadCourses();
      videos = await _service.loadVideos();
      chat = await _service.loadChat();
      games = await _service.loadGames();
      gameStats = await _service.loadGameStats();
      rooms = await _service.loadRooms();
      devices = await _service.loadDevices();
      profile = await _service.loadProfile();
      aiChat = [
        ChatItem(
          sender: 'NeuroBot',
          message:
              'Hi! I am NeuroBot. Type any question and I will answer in text.',
          time: _now(),
          isUser: false,
        ),
      ];
    } catch (e) {
      error = 'Could not load Deaf Mode data. ($e)';
    }
    loading = false;
    _notify();
  }

  String _now() {
    final now = DateTime.now();
    final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final m = now.minute.toString().padLeft(2, '0');
    final suffix = now.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $suffix';
  }

  void setAiMode(bool value) {
    if (aiMode == value) return;
    aiMode = value;
    _notify();
  }

  Future<void> sendChat(String message) async {
    final text = message.trim();
    if (text.isEmpty) return;
    chat.add(
      ChatItem(
        sender: profile.name.isEmpty ? 'You' : profile.name,
        message: text,
        time: _now(),
        isUser: true,
      ),
    );
    _notify();
    await _service.saveChat(chat);
  }

  Future<void> sendAi(String message) async {
    final text = message.trim();
    if (text.isEmpty || aiThinking) return;
    final history = aiChat
        .skip(1) // greeting
        .map((m) => {'role': m.isUser ? 'user' : 'model', 'text': m.message})
        .toList();
    aiChat.add(
      ChatItem(sender: 'You', message: text, time: _now(), isUser: true),
    );
    aiThinking = true;
    _notify();
    final reply = await _ai.sendWithHistory(
      text,
      history.length > 12 ? history.sublist(history.length - 12) : history,
    );
    aiChat.add(
      ChatItem(sender: 'NeuroBot', message: reply, time: _now(), isUser: false),
    );
    aiThinking = false;
    _notify();
  }

  Future<void> toggleDevice(int index, bool value) async {
    devices[index].on = value;
    _notify();
    await _service.saveDevices(devices);
  }

  Future<void> updateProfile(UserProfile updated) async {
    profile = updated;
    _notify();
    await _service.saveProfile(updated);
  }

  /// Marks the next lesson of [course] as done. Returns true when the course is complete.
  Future<bool> completeLesson(CourseItem course) async {
    final done = (course.completedLessons + 1).clamp(0, course.lessons);
    course.progress = done / course.lessons;
    _notify();
    await _service.saveCourseProgress(courses);
    return done >= course.lessons;
  }

  Future<void> toggleJoinRoom(RoomItem room) async {
    room.joined = !room.joined;
    room.members += room.joined ? 1 : -1;
    room.online += room.joined ? 1 : -1;
    _notify();
    await _service.saveJoinedRooms(rooms);
  }

  Future<void> createRoom(
    String title,
    String description,
    String emoji,
  ) async {
    final room = RoomItem(
      title: title,
      description: description.isEmpty ? 'New community room' : description,
      members: 1,
      online: 1,
      emoji: emoji,
      joined: true,
    );
    rooms.insert(0, room);
    _notify();
    await _service.saveCustomRooms(rooms);
    await _service.saveJoinedRooms(rooms);
  }

  /// Records a finished game and returns the points earned.
  Future<int> recordGame(GameItem game, double score) async {
    final earned = (game.points * score.clamp(0.0, 1.0)).round();
    gameStats.totalPoints += earned;
    gameStats.gamesPlayed += 1;
    final prev = gameStats.best[game.title] ?? 0;
    if (earned >= prev) gameStats.best[game.title] = earned;
    _notify();
    await _service.saveGameStats(gameStats);
    return earned;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
