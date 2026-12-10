import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/deaf_ui_controller.dart';
import '../models/deaf_ui_models.dart';
import '../widgets/deaf_theme.dart';

class LessonScreen extends StatelessWidget {
  const LessonScreen({super.key, required this.course});
  final CourseItem course;

  Future<void> _next(BuildContext context) async {
    final c = context.read<DeafUiController>();
    if (course.completedLessons >= course.lessons) {
      _snack(context, '🎉 You have finished every lesson in this course.');
      return;
    }
    final finished = await c.completeLesson(course);
    if (!context.mounted) return;
    _snack(
      context,
      finished
          ? '🎉 Course complete! Take the quiz to check what you learned.'
          : '✅ Lesson ${course.completedLessons} done. Now on lesson ${course.completedLessons + 1}.',
    );
  }

  void _snack(BuildContext context, String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _quiz(BuildContext context) async {
    if (course.quiz.isEmpty) {
      _snack(context, 'No quiz for this course yet.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => _QuizDialog(questions: course.quiz),
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<DeafUiController>();
    final done = course.completedLessons;
    final current = (done + 1).clamp(1, course.lessons);
    final complete = done >= course.lessons;
    return Scaffold(
      backgroundColor: DeafTheme.bg,
      appBar: AppBar(
        title: Text(course.title),
        backgroundColor: DeafTheme.orangeA,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            height: 200,
            decoration: BoxDecoration(
              gradient: DeafTheme.topGradient,
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(course.icon, style: const TextStyle(fontSize: 56)),
                const SizedBox(height: 8),
                Text(
                  complete
                      ? 'Course complete'
                      : 'Lesson $current of ${course.lessons}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Video (with captions)',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: course.progress,
              minHeight: 10,
              backgroundColor: Colors.white,
              valueColor: const AlwaysStoppedAnimation<Color>(
                DeafTheme.orangeA,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$done of ${course.lessons} lessons completed',
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              course.summary.isEmpty
                  ? 'Read the captions and follow the visual examples, then press Next.'
                  : course.summary,
              style: const TextStyle(height: 1.5, fontSize: 15),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    foregroundColor: DeafTheme.orangeB,
                  ),
                  child: const Text('Back'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: complete ? null : () => _next(context),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor: DeafTheme.orangeA,
                  ),
                  child: Text(complete ? 'Completed' : 'Next'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => _quiz(context),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              backgroundColor: DeafTheme.orangeB,
            ),
            child: const Text('Quiz'),
          ),
        ],
      ),
    );
  }
}

class _QuizDialog extends StatefulWidget {
  const _QuizDialog({required this.questions});
  final List<QuizQuestion> questions;

  @override
  State<_QuizDialog> createState() => _QuizDialogState();
}

class _QuizDialogState extends State<_QuizDialog> {
  int _index = 0;
  int _score = 0;
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final finished = _index >= widget.questions.length;
    if (finished) {
      return AlertDialog(
        title: const Text('Quiz complete'),
        content: Text(
          'You got $_score out of ${widget.questions.length} correct.',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              _index = 0;
              _score = 0;
              _picked = null;
            }),
            child: const Text('Try again'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: DeafTheme.orangeA),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      );
    }
    final q = widget.questions[_index];
    return AlertDialog(
      title: Text('Question ${_index + 1} of ${widget.questions.length}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            q.question,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < q.options.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.all(12),
                  backgroundColor: _picked == null
                      ? null
                      : i == q.answer
                      ? const Color(0xFFDCFCE7)
                      : i == _picked
                      ? const Color(0xFFFEE2E2)
                      : null,
                ),
                onPressed: _picked != null
                    ? null
                    : () => setState(() {
                        _picked = i;
                        if (i == q.answer) _score++;
                      }),
                child: Text(
                  q.options[i],
                  style: const TextStyle(color: Colors.black87),
                ),
              ),
            ),
          if (_picked != null)
            Text(
              _picked == q.answer
                  ? '✅ Correct!'
                  : '❌ Not quite — the green answer is right.',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
        ],
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: DeafTheme.orangeA),
          onPressed: _picked == null
              ? null
              : () => setState(() {
                  _index++;
                  _picked = null;
                }),
          child: Text(
            _index == widget.questions.length - 1 ? 'Finish' : 'Next',
          ),
        ),
      ],
    );
  }
}
