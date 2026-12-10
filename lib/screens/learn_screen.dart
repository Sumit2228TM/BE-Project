import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/vocal_controller.dart';
import '../vocal_navigation.dart';
import '../widgets/vocal_sub_header.dart';

/// Audio Learning — course list, voice banner, progress, bottom nav (Learn active).
class LearnScreen extends StatelessWidget {
  const LearnScreen({super.key});

  static const _headerGrad = LinearGradient(
    colors: [Color(0xFF004AAD), Color(0xFF007AFF)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const _numGrad = LinearGradient(
    colors: [Color(0xFF8E2DE2), Color(0xFF4A00E0)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  @override
  Widget build(BuildContext context) {
    return VocalSubScaffold(
      title: 'Audio Learning',
      navIndex: 0,
      onNavTap: (i) => pushVocalSection(context, i),
      body: Stack(
        clipBehavior: Clip.none,
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
            children: [
              const SizedBox(height: 12),
              _VoiceBanner(),
              const SizedBox(height: 20),
              Consumer<VocalController>(
                builder: (context, controller, _) {
                  return Column(
                    children: List.generate(controller.courses.length, (index) {
                      final title = controller.courses[index];
                      final progress = controller.lessonProgress[index] ?? 0.0;
                      return Padding(
                        padding: EdgeInsets.only(
                          bottom: index == controller.courses.length - 1
                              ? 0
                              : 16,
                        ),
                        child: _CourseCard(
                          index: index + 1,
                          title: title,
                          instructor: 'NeuroBot Lesson Guide',
                          duration: '${30 + index * 5} min',
                          progress: progress,
                          active: controller.activeCourseIndex == index,
                          numGradient: _numGrad,
                          onPlay: () => controller.playCourse(index),
                          onNext: () => controller.nextLessonFor(index),
                          onAnnounce: () => controller.describeCourse(index),
                        ),
                      );
                    }),
                  );
                },
              ),
            ],
          ),
          const Positioned(right: 18, bottom: 18, child: VocalEmergencyFab()),
        ],
      ),
    );
  }
}

class _VoiceBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF2563EB),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.mic_rounded, color: Colors.white, size: 28),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              'Say a course name, for example English Speaking or Coding Basics. Say continue for the next step.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.98),
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CourseCard extends StatelessWidget {
  const _CourseCard({
    required this.index,
    required this.title,
    required this.instructor,
    required this.duration,
    required this.progress,
    required this.active,
    required this.numGradient,
    required this.onPlay,
    required this.onNext,
    required this.onAnnounce,
  });

  final int index;
  final String title;
  final String instructor;
  final String duration;
  final double progress;
  final bool active;
  final Gradient numGradient;
  final VoidCallback onPlay;
  final VoidCallback onNext;
  final VoidCallback onAnnounce;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: active ? const Color(0xFF2563EB) : Colors.transparent,
          width: 2,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: numGradient,
                ),
                alignment: Alignment.center,
                child: Text(
                  '$index',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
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
                    const SizedBox(height: 4),
                    Text(
                      instructor,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF666666),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          size: 16,
                          color: Colors.grey.shade600,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          duration,
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: const Color(0xFFE5E7EB),
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xFF2563EB),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                '${(progress * 100).round()}% Complete',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              ),
              const Spacer(),
              if (active)
                const Row(
                  children: [
                    Icon(
                      Icons.graphic_eq_rounded,
                      size: 16,
                      color: Color(0xFF2563EB),
                    ),
                    SizedBox(width: 4),
                    Text(
                      'Now playing',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF2563EB),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Material(
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    onTap: onPlay,
                    borderRadius: BorderRadius.circular(12),
                    child: Ink(
                      height: 48,
                      decoration: const BoxDecoration(
                        gradient: LearnScreen._headerGrad,
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Play',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _SmallGreyButton(
                icon: Icons.skip_next_rounded,
                tooltip: 'Next step',
                onTap: onNext,
              ),
              const SizedBox(width: 10),
              _SmallGreyButton(
                icon: Icons.volume_up_rounded,
                tooltip: 'About this course',
                onTap: onAnnounce,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SmallGreyButton extends StatelessWidget {
  const _SmallGreyButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0xFFE5E7EB),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, color: const Color(0xFF374151)),
          ),
        ),
      ),
    );
  }
}
