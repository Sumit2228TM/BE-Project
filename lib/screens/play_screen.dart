import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/vocal_controller.dart';
import '../vocal_navigation.dart';
import '../widgets/vocal_sub_header.dart';

/// Voice Games — score card, game list, bottom nav (Play active).
class PlayScreen extends StatelessWidget {
  const PlayScreen({super.key});

  static const _scoreGrad = LinearGradient(
    colors: [Color(0xFF1D4ED8), Color(0xFF2563EB)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  @override
  Widget build(BuildContext context) {
    final c = context.watch<VocalController>();
    final active = c.mode == VocalModeState.gameMode
        ? c.activeGame
        : VocalGameKind.none;
    return VocalSubScaffold(
      title: 'Voice Games',
      navIndex: 2,
      onNavTap: (i) => pushVocalSection(context, i),
      body: Stack(
        clipBehavior: Clip.none,
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 20,
                ),
                decoration: BoxDecoration(
                  gradient: _scoreGrad,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Your Score',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _formatScore(c.totalScore),
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: const Icon(
                        Icons.emoji_events_outlined,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              _GameCard(
                title: 'Audio Quiz Challenge',
                description: 'Answer questions using voice',
                difficulty: 'Easy',
                points: '${VocalController.quizPoints} points per answer',
                voiceHint: 'Say "quiz game"',
                playing: active == VocalGameKind.quiz,
                onPlay: c.startQuizGame,
              ),
              const SizedBox(height: 16),
              _GameCard(
                title: 'Sound Memory Game',
                description: 'Repeat the number sequence you hear',
                difficulty: 'Medium',
                points: '${VocalController.memoryPoints} points per level',
                voiceHint: 'Say "memory game"',
                playing: active == VocalGameKind.memory,
                onPlay: c.startMemoryGame,
              ),
              const SizedBox(height: 16),
              _GameCard(
                title: 'Voice Riddles',
                description: 'Solve riddles by voice',
                difficulty: 'Hard',
                points: '${VocalController.riddlePoints} points per riddle',
                voiceHint: 'Say "riddle game"',
                playing: active == VocalGameKind.riddle,
                onPlay: c.startRiddleGame,
              ),
            ],
          ),
          const Positioned(right: 18, bottom: 18, child: VocalEmergencyFab()),
        ],
      ),
    );
  }
}

String _formatScore(int score) {
  final s = score.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

class _GameCard extends StatelessWidget {
  const _GameCard({
    required this.title,
    required this.description,
    required this.difficulty,
    required this.points,
    required this.voiceHint,
    required this.playing,
    required this.onPlay,
  });

  final String title;
  final String description;
  final String difficulty;
  final String points;
  final String voiceHint;
  final bool playing;
  final Future<void> Function() onPlay;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: playing ? const Color(0xFF2563EB) : Colors.transparent,
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF7C3AED), Color(0xFF5B21B6)],
                  ),
                ),
                child: const Icon(Icons.star_rounded, color: Colors.white),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF000000),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      description,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF666666),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text(
                          difficulty,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            points,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              color: Color(0xFF6B7280),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      voiceHint,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontStyle: FontStyle.italic,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: Material(
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: onPlay,
                borderRadius: BorderRadius.circular(12),
                child: Ink(
                  height: 48,
                  decoration: BoxDecoration(
                    color: playing
                        ? const Color(0xFF16A34A)
                        : const Color(0xFF2563EB),
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        playing
                            ? Icons.replay_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        playing ? 'Playing — tap to restart' : 'Play Now',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
