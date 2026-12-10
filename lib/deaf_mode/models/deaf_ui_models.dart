class QuizQuestion {
  QuizQuestion({
    required this.question,
    required this.options,
    required this.answer,
  });

  final String question;
  final List<String> options;

  /// Index into [options].
  final int answer;

  factory QuizQuestion.fromJson(Map<String, dynamic> json) => QuizQuestion(
    question: json['q'] as String,
    options: List<String>.from(json['options'] as List),
    answer: (json['answer'] as num).toInt(),
  );
}

class CourseItem {
  CourseItem({
    required this.id,
    required this.title,
    required this.lessons,
    required this.progress,
    required this.icon,
    this.summary = '',
    this.quiz = const [],
  });

  final String id;
  final String title;
  final int lessons;
  double progress;
  final String icon;
  final String summary;
  final List<QuizQuestion> quiz;

  /// Lessons finished so far, derived from [progress].
  int get completedLessons => (progress * lessons).round().clamp(0, lessons);

  factory CourseItem.fromJson(Map<String, dynamic> json) => CourseItem(
    id: json['id'] as String,
    title: json['title'] as String,
    lessons: (json['lessons'] as num).toInt(),
    progress: (json['progress'] as num).toDouble(),
    icon: json['icon'] as String,
    summary: json['summary'] as String? ?? '',
    quiz: (json['quiz'] as List? ?? const [])
        .map((e) => QuizQuestion.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
  );
}

class VideoItem {
  VideoItem({
    required this.title,
    required this.duration,
    required this.thumbnail,
    required this.captions,
  });

  final String title;
  final String duration;
  final String thumbnail;
  final bool captions;

  factory VideoItem.fromJson(Map<String, dynamic> json) => VideoItem(
    title: json['title'] as String,
    duration: json['duration'] as String,
    thumbnail: json['thumbnail'] as String,
    captions: json['captions'] as bool,
  );
}

class ChatItem {
  ChatItem({
    required this.sender,
    required this.message,
    required this.time,
    required this.isUser,
  });

  final String sender;
  final String message;
  final String time;
  final bool isUser;

  factory ChatItem.fromJson(Map<String, dynamic> json) => ChatItem(
    sender: json['sender'] as String,
    message: json['message'] as String,
    time: json['time'] as String,
    isUser: json['isUser'] as bool,
  );
}

class GameItem {
  GameItem({
    required this.title,
    required this.subtitle,
    required this.level,
    required this.points,
    required this.emoji,
  });

  final String title;
  final String subtitle;
  final String level;
  final int points;
  final String emoji;

  factory GameItem.fromJson(Map<String, dynamic> json) => GameItem(
    title: json['title'] as String,
    subtitle: json['subtitle'] as String,
    level: json['level'] as String,
    points: (json['points'] as num).toInt(),
    emoji: json['emoji'] as String,
  );
}

/// Points and records from the Deaf Mode games (saved on the device).
class GameStats {
  GameStats({
    this.totalPoints = 0,
    this.gamesPlayed = 0,
    Map<String, int>? best,
  }) : best = best ?? <String, int>{};

  int totalPoints;
  int gamesPlayed;

  /// Best points per game title.
  final Map<String, int> best;

  /// Achievements unlocked: first game, every game tried, 1000 points,
  /// 10 games played, 5000 points.
  int get achievements {
    var n = 0;
    if (gamesPlayed >= 1) n++;
    if (best.length >= 6) n++;
    if (totalPoints >= 1000) n++;
    if (gamesPlayed >= 10) n++;
    if (totalPoints >= 5000) n++;
    return n;
  }

  Map<String, dynamic> toJson() => {
    'totalPoints': totalPoints,
    'gamesPlayed': gamesPlayed,
    'best': best,
  };

  factory GameStats.fromJson(Map<String, dynamic> json) => GameStats(
    totalPoints: (json['totalPoints'] as num?)?.toInt() ?? 0,
    gamesPlayed: (json['gamesPlayed'] as num?)?.toInt() ?? 0,
    best: (json['best'] as Map?)?.map(
      (k, v) => MapEntry(k as String, (v as num).toInt()),
    ),
  );
}

class RoomItem {
  RoomItem({
    required this.title,
    required this.description,
    required this.members,
    required this.online,
    required this.emoji,
    this.joined = false,
  });

  final String title;
  final String description;
  int members;
  int online;
  final String emoji;
  bool joined;

  factory RoomItem.fromJson(Map<String, dynamic> json) => RoomItem(
    title: json['title'] as String,
    description: json['description'] as String,
    members: (json['members'] as num).toInt(),
    online: (json['online'] as num).toInt(),
    emoji: json['emoji'] as String,
  );
}

class DeviceItem {
  DeviceItem({
    required this.name,
    required this.room,
    required this.icon,
    required this.on,
  });

  final String name;
  final String room;
  final String icon;
  bool on;

  factory DeviceItem.fromJson(Map<String, dynamic> json) => DeviceItem(
    name: json['name'] as String,
    room: json['room'] as String,
    icon: json['icon'] as String,
    on: json['on'] as bool,
  );
}

class UserProfile {
  UserProfile({required this.name, required this.email, required this.phone});

  final String name;
  final String email;
  final String phone;

  UserProfile copyWith({String? name, String? email, String? phone}) =>
      UserProfile(
        name: name ?? this.name,
        email: email ?? this.email,
        phone: phone ?? this.phone,
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    'email': email,
    'phone': phone,
  };

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
    name: json['name'] as String? ?? '',
    email: json['email'] as String? ?? '',
    phone: json['phone'] as String? ?? '',
  );
}
