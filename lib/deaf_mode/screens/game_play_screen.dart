import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/deaf_ui_controller.dart';
import '../models/deaf_ui_models.dart';
import '../widgets/deaf_theme.dart';

/// Plays one of the Deaf Mode games. All games are fully visual (no sound).
class GamePlayScreen extends StatefulWidget {
  const GamePlayScreen({super.key, required this.game});
  final GameItem game;

  @override
  State<GamePlayScreen> createState() => _GamePlayScreenState();
}

class _GamePlayScreenState extends State<GamePlayScreen> {
  int _round = 0; // bump to restart the game
  int? _earned;
  double _score = 0;

  Future<void> _finish(double score) async {
    final earned = await context.read<DeafUiController>().recordGame(
      widget.game,
      score,
    );
    if (!mounted) return;
    setState(() {
      _score = score;
      _earned = earned;
    });
  }

  void _restart() => setState(() {
    _earned = null;
    _round++;
  });

  Widget _gameFor(String title) {
    final key = ValueKey(_round);
    return switch (title.toLowerCase()) {
      'memory' => _MemoryGame(key: key, onFinish: _finish),
      'sign match' => _SignMatchGame(key: key, onFinish: _finish),
      'pattern puzzle' => _PatternGame(key: key, onFinish: _finish),
      'color match' => _ColorMatchGame(key: key, onFinish: _finish),
      'shape shifter' => _ShapeShifterGame(key: key, onFinish: _finish),
      'word builder' => _WordBuilderGame(key: key, onFinish: _finish),
      _ => _MemoryGame(key: key, onFinish: _finish),
    };
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    final best = context.watch<DeafUiController>().gameStats.best[g.title];
    return Scaffold(
      backgroundColor: DeafTheme.bg,
      appBar: AppBar(
        backgroundColor: DeafTheme.orangeA,
        foregroundColor: Colors.white,
        title: Text(
          '${g.emoji}  ${g.title}',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          if (best != null)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Center(
                child: Text(
                  'Best ☆ $best',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: _earned == null
                  ? Padding(
                      key: ValueKey('game$_round'),
                      padding: const EdgeInsets.all(16),
                      child: _gameFor(g.title),
                    )
                  : _ResultCard(
                      key: const ValueKey('result'),
                      game: g,
                      score: _score,
                      earned: _earned!,
                      onAgain: _restart,
                      onBack: () => Navigator.of(context).pop(),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    super.key,
    required this.game,
    required this.score,
    required this.earned,
    required this.onAgain,
    required this.onBack,
  });

  final GameItem game;
  final double score;
  final int earned;
  final VoidCallback onAgain;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final stars = score >= 0.85 ? 3 : (score >= 0.5 ? 2 : 1);
    final title = score >= 0.85
        ? 'Excellent!'
        : score >= 0.5
        ? 'Well done!'
        : 'Good try!';
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(game.emoji, style: const TextStyle(fontSize: 72)),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 3; i++)
                Icon(
                  i < stars ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: const Color(0xFFF59E0B),
                  size: 40,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              gradient: DeafTheme.topGradient,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '+$earned points',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onBack,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: const BorderSide(color: DeafTheme.orangeA),
                    foregroundColor: DeafTheme.orangeB,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'All games',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: onAgain,
                  style: FilledButton.styleFrom(
                    backgroundColor: DeafTheme.orangeA,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Play again',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

typedef _Finish = Future<void> Function(double score);

/// Header line used by the round-based games.
class _RoundHeader extends StatelessWidget {
  const _RoundHeader({
    required this.round,
    required this.total,
    required this.correct,
    required this.prompt,
  });
  final int round;
  final int total;
  final int correct;
  final String prompt;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Text(
              'Round ${min(round + 1, total)} of $total',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Colors.black54,
              ),
            ),
            const Spacer(),
            const Icon(
              Icons.check_circle_rounded,
              color: Color(0xFF16A34A),
              size: 18,
            ),
            const SizedBox(width: 4),
            Text(
              '$correct',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: round / total,
            minHeight: 8,
            backgroundColor: Colors.white,
            valueColor: const AlwaysStoppedAnimation(DeafTheme.orangeA),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          prompt,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

/// A big answer button that turns green/red after an answer.
class _AnswerButton extends StatelessWidget {
  const _AnswerButton({required this.child, required this.onTap, this.state});

  final Widget child;
  final VoidCallback? onTap;

  /// null = neutral, true = correct, false = wrong.
  final bool? state;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      true => const Color(0xFFDCFCE7),
      false => const Color(0xFFFEE2E2),
      null => Colors.white,
    };
    final border = switch (state) {
      true => const Color(0xFF16A34A),
      false => const Color(0xFFDC2626),
      null => const Color(0xFFF1E4D3),
    };
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border, width: 2),
          ),
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Memory: find the matching pairs.
// ---------------------------------------------------------------------------

class _MemoryGame extends StatefulWidget {
  const _MemoryGame({super.key, required this.onFinish});
  final _Finish onFinish;

  @override
  State<_MemoryGame> createState() => _MemoryGameState();
}

class _MemoryGameState extends State<_MemoryGame> {
  static const _faces = ['🐶', '🍎', '⭐', '🚗', '🎈', '🌸'];
  late final List<String> _cards = [..._faces, ..._faces]..shuffle(Random());
  final Set<int> _matched = {};
  final List<int> _open = [];
  int _moves = 0;
  bool _busy = false;

  void _tap(int i) {
    if (_busy || _matched.contains(i) || _open.contains(i)) return;
    setState(() => _open.add(i));
    if (_open.length < 2) return;
    _moves++;
    final a = _open[0], b = _open[1];
    if (_cards[a] == _cards[b]) {
      setState(() {
        _matched.addAll([a, b]);
        _open.clear();
      });
      if (_matched.length == _cards.length) {
        final score = (1 - (_moves - 6) / 14).clamp(0.3, 1.0);
        Future<void>.delayed(
          const Duration(milliseconds: 500),
          () => widget.onFinish(score),
        );
      }
    } else {
      _busy = true;
      Timer(const Duration(milliseconds: 750), () {
        if (!mounted) return;
        setState(() {
          _open.clear();
          _busy = false;
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Find all matching pairs',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              'Moves: $_moves',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Colors.black54,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(
              'Pairs: ${_matched.length ~/ 2} / ${_faces.length}',
              style: const TextStyle(color: Colors.black54),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              const cols = 3, rows = 4, gap = 10.0;
              final w = (c.maxWidth - gap * (cols - 1)) / cols;
              final h = (c.maxHeight - gap * (rows - 1)) / rows;
              final side = min(w, h);
              return Center(
                child: SizedBox(
                  width: side * cols + gap * (cols - 1),
                  child: Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (var i = 0; i < _cards.length; i++)
                        SizedBox(
                          width: side,
                          height: side,
                          child: _MemoryCard(
                            face: _cards[i],
                            shown: _open.contains(i) || _matched.contains(i),
                            matched: _matched.contains(i),
                            onTap: () => _tap(i),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MemoryCard extends StatelessWidget {
  const _MemoryCard({
    required this.face,
    required this.shown,
    required this.matched,
    required this.onTap,
  });
  final String face;
  final bool shown;
  final bool matched;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: shown
          ? (matched ? const Color(0xFFDCFCE7) : Colors.white)
          : DeafTheme.orangeA,
      borderRadius: BorderRadius.circular(16),
      elevation: shown ? 0 : 2,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (child, anim) =>
              ScaleTransition(scale: anim, child: child),
          child: shown
              ? FittedBox(
                  key: const ValueKey('face'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(face, style: const TextStyle(fontSize: 44)),
                  ),
                )
              : const Icon(
                  Icons.question_mark_rounded,
                  key: ValueKey('back'),
                  color: Colors.white,
                  size: 36,
                ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared helper for multiple-choice rounds.
// ---------------------------------------------------------------------------

mixin _Rounds<T extends StatefulWidget> on State<T> {
  int round = 0;
  int correct = 0;
  int? picked;
  int get total;
  _Finish get onFinish;

  void answer(int index, int right) {
    if (picked != null) return;
    setState(() {
      picked = index;
      if (index == right) correct++;
    });
    Timer(const Duration(milliseconds: 750), () {
      if (!mounted) return;
      if (round + 1 >= total) {
        setState(() => round = total);
        onFinish(correct / total);
      } else {
        setState(() {
          round++;
          picked = null;
        });
        onNextRound();
      }
    });
  }

  void onNextRound() {}

  bool? stateFor(int index, int right) {
    if (picked == null) return null;
    if (index == right) return true;
    if (index == picked) return false;
    return null;
  }
}

// ---------------------------------------------------------------------------
// Sign Match: what does this hand sign mean?
// ---------------------------------------------------------------------------

class _SignMatchGame extends StatefulWidget {
  const _SignMatchGame({super.key, required this.onFinish});
  final _Finish onFinish;

  @override
  State<_SignMatchGame> createState() => _SignMatchGameState();
}

class _SignMatchGameState extends State<_SignMatchGame> with _Rounds {
  static const _signs = [
    ('👋', 'Hello'),
    ('👍', 'Good'),
    ('🤟', 'I love you'),
    ('✌️', 'Peace'),
    ('👌', 'Okay'),
    ('🙏', 'Thank you'),
    ('✋', 'Stop'),
    ('👏', 'Well done'),
    ('🤞', 'Good luck'),
    ('☝️', 'Wait'),
  ];
  final _rnd = Random();
  late final List<(String, String)> _order = [..._signs]..shuffle(_rnd);
  late List<String> _options;
  late int _right;

  @override
  int get total => 8;
  @override
  _Finish get onFinish => widget.onFinish;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void onNextRound() => setState(_prepare);

  void _prepare() {
    final answer = _order[round].$2;
    final others = _signs.map((s) => s.$2).where((m) => m != answer).toList()
      ..shuffle(_rnd);
    _options = [answer, ...others.take(3)]..shuffle(_rnd);
    _right = _options.indexOf(answer);
  }

  @override
  Widget build(BuildContext context) {
    if (round >= total) return const SizedBox.shrink();
    return Column(
      children: [
        _RoundHeader(
          round: round,
          total: total,
          correct: correct,
          prompt: 'What does this sign mean?',
        ),
        Expanded(
          child: Center(
            child: Container(
              padding: const EdgeInsets.all(26),
              decoration: BoxDecoration(
                color: const Color(0xFFFFE8D6),
                borderRadius: BorderRadius.circular(30),
              ),
              child: Text(
                _order[round].$1,
                style: const TextStyle(fontSize: 96),
              ),
            ),
          ),
        ),
        for (var i = 0; i < _options.length; i++) ...[
          SizedBox(
            width: double.infinity,
            child: _AnswerButton(
              state: stateFor(i, _right),
              onTap: () => answer(i, _right),
              child: Text(
                _options[i],
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Pattern Puzzle: what comes next?
// ---------------------------------------------------------------------------

class _PatternGame extends StatefulWidget {
  const _PatternGame({super.key, required this.onFinish});
  final _Finish onFinish;

  @override
  State<_PatternGame> createState() => _PatternGameState();
}

class _PatternGameState extends State<_PatternGame> with _Rounds {
  static const _symbols = ['🔴', '🟦', '🟡', '🟩', '🔺', '⭐', '🟣', '🔶'];
  static const _shapes = [
    [0, 1],
    [0, 1, 2],
    [0, 0, 1],
    [0, 1, 1],
    [0, 1, 2, 1],
  ];
  final _rnd = Random();
  late List<String> _sequence;
  late List<String> _options;
  late int _right;

  @override
  int get total => 8;
  @override
  _Finish get onFinish => widget.onFinish;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void onNextRound() => setState(_prepare);

  void _prepare() {
    final shape =
        _shapes[min(round ~/ 2 + _rnd.nextInt(2), _shapes.length - 1)];
    final pool = [..._symbols]..shuffle(_rnd);
    final unit = shape.map((i) => pool[i]).toList();
    final full = List.generate(7, (i) => unit[i % unit.length]);
    _sequence = full.sublist(0, 6);
    final answer = full[6];
    final wrong = pool.where((s) => s != answer).take(3).toList();
    _options = [answer, ...wrong]..shuffle(_rnd);
    _right = _options.indexOf(answer);
  }

  @override
  Widget build(BuildContext context) {
    if (round >= total) return const SizedBox.shrink();
    return Column(
      children: [
        _RoundHeader(
          round: round,
          total: total,
          correct: correct,
          prompt: 'Which one comes next?',
        ),
        Expanded(
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: FittedBox(
                child: Row(
                  children: [
                    for (final s in _sequence)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(s, style: const TextStyle(fontSize: 40)),
                      ),
                    Container(
                      margin: const EdgeInsets.only(left: 6),
                      width: 52,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: DeafTheme.orangeA,
                          width: 2.5,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: picked == null
                          ? const Text(
                              '?',
                              style: TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                color: DeafTheme.orangeA,
                              ),
                            )
                          : Text(
                              _options[_right],
                              style: const TextStyle(fontSize: 34),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          children: [
            for (var i = 0; i < _options.length; i++)
              _AnswerButton(
                state: stateFor(i, _right),
                onTap: () => answer(i, _right),
                child: FittedBox(
                  child: Text(
                    _options[i],
                    style: const TextStyle(fontSize: 38),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Color Match: does the word match its colour? (30-second round)
// ---------------------------------------------------------------------------

class _ColorMatchGame extends StatefulWidget {
  const _ColorMatchGame({super.key, required this.onFinish});
  final _Finish onFinish;

  @override
  State<_ColorMatchGame> createState() => _ColorMatchGameState();
}

class _ColorMatchGameState extends State<_ColorMatchGame> {
  static const _colors = [
    ('RED', Color(0xFFDC2626)),
    ('BLUE', Color(0xFF2563EB)),
    ('GREEN', Color(0xFF16A34A)),
    ('YELLOW', Color(0xFFEAB308)),
    ('PURPLE', Color(0xFF9333EA)),
  ];
  final _rnd = Random();
  int _word = 0;
  int _ink = 0;
  int _correct = 0;
  int _wrong = 0;
  int _left = 30;
  bool? _flash;
  Timer? _timer;
  bool _started = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _start() {
    setState(() {
      _started = true;
      _next();
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_left <= 1) {
        t.cancel();
        setState(() => _left = 0);
        widget.onFinish(((_correct - _wrong * 0.5) / 15).clamp(0.0, 1.0));
      } else {
        setState(() => _left--);
      }
    });
  }

  void _next() {
    _word = _rnd.nextInt(_colors.length);
    _ink = _rnd.nextBool()
        ? _word
        : (_word + 1 + _rnd.nextInt(_colors.length - 1)) % _colors.length;
  }

  void _answer(bool saysMatch) {
    if (_left == 0) return;
    final ok = saysMatch == (_word == _ink);
    setState(() {
      if (ok) {
        _correct++;
      } else {
        _wrong++;
      }
      _flash = ok;
      _next();
    });
    Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_started) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('🎨', style: TextStyle(fontSize: 72)),
          const SizedBox(height: 12),
          const Text(
            'A colour word appears in some colour.\nDoes the WORD match the COLOUR it is written in?',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Answer as many as you can in 30 seconds.',
            style: TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _start,
            style: FilledButton.styleFrom(
              backgroundColor: DeafTheme.orangeA,
              padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
            ),
            child: const Text(
              'Start',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      );
    }
    final (word, _) = _colors[_word];
    final (_, ink) = _colors[_ink];
    return Column(
      children: [
        Row(
          children: [
            const Icon(Icons.timer_outlined, size: 20),
            const SizedBox(width: 4),
            Text(
              '$_left s',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const Spacer(),
            const Icon(
              Icons.check_circle_rounded,
              color: Color(0xFF16A34A),
              size: 18,
            ),
            Text(
              ' $_correct   ',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const Icon(
              Icons.cancel_rounded,
              color: Color(0xFFDC2626),
              size: 18,
            ),
            Text(
              ' $_wrong',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: _left / 30,
            minHeight: 8,
            backgroundColor: Colors.white,
            valueColor: const AlwaysStoppedAnimation(DeafTheme.orangeA),
          ),
        ),
        Expanded(
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  width: 3,
                  color: switch (_flash) {
                    true => const Color(0xFF16A34A),
                    false => const Color(0xFFDC2626),
                    null => Colors.transparent,
                  },
                ),
              ),
              child: Text(
                word,
                style: TextStyle(
                  fontSize: 56,
                  fontWeight: FontWeight.w900,
                  color: ink,
                ),
              ),
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: _AnswerButton(
                onTap: () => _answer(false),
                child: const Text(
                  '✗  No',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _AnswerButton(
                onTap: () => _answer(true),
                child: const Text(
                  '✓  Yes',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Shape Shifter: rotate the piece to fit the outline.
// ---------------------------------------------------------------------------

class _ShapeShifterGame extends StatefulWidget {
  const _ShapeShifterGame({super.key, required this.onFinish});
  final _Finish onFinish;

  @override
  State<_ShapeShifterGame> createState() => _ShapeShifterGameState();
}

class _ShapeShifterGameState extends State<_ShapeShifterGame> {
  static const _icons = [
    Icons.navigation_rounded,
    Icons.flag_rounded,
    Icons.music_note_rounded,
    Icons.turn_right_rounded,
    Icons.call_made_rounded,
    Icons.directions_walk_rounded,
  ];
  static const total = 6;
  final _rnd = Random();
  int _round = 0;
  int _correct = 0;
  int _target = 0; // quarter turns
  int _piece = 0; // quarter turns (can grow beyond 3 for smooth animation)
  bool? _result;
  late final List<IconData> _order = [..._icons]..shuffle(_rnd);

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  void _prepare() {
    _target = _rnd.nextInt(4);
    _piece = (_target + 1 + _rnd.nextInt(3)) % 4;
    _result = null;
  }

  void _fit() {
    if (_result != null) return;
    final ok = _piece % 4 == _target;
    setState(() {
      _result = ok;
      if (ok) _correct++;
    });
    Timer(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      if (_round + 1 >= total) {
        widget.onFinish(_correct / total);
      } else {
        setState(() {
          _round++;
          _prepare();
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final icon = _order[_round];
    final color = switch (_result) {
      true => const Color(0xFF16A34A),
      false => const Color(0xFFDC2626),
      null => DeafTheme.orangeA,
    };
    return Column(
      children: [
        _RoundHeader(
          round: _round,
          total: total,
          correct: _correct,
          prompt:
              'Rotate the orange piece until it matches the grey shape, then tap Fit.',
        ),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RotatedBox(
                    quarterTurns: _target,
                    child: Icon(icon, size: 110, color: Colors.black26),
                  ),
                  const Text('Shape', style: TextStyle(color: Colors.black54)),
                ],
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedRotation(
                    turns: _piece / 4,
                    duration: const Duration(milliseconds: 220),
                    child: Icon(icon, size: 110, color: color),
                  ),
                  const Text(
                    'Your piece',
                    style: TextStyle(color: Colors.black54),
                  ),
                ],
              ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: _AnswerButton(
                onTap: _result == null
                    ? () => setState(() => _piece -= 1)
                    : null,
                child: const Icon(Icons.rotate_left_rounded, size: 32),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: _AnswerButton(
                state: _result,
                onTap: _fit,
                child: const Text(
                  'Fit',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _AnswerButton(
                onTap: _result == null
                    ? () => setState(() => _piece += 1)
                    : null,
                child: const Icon(Icons.rotate_right_rounded, size: 32),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Word Builder: spell the word for the picture.
// ---------------------------------------------------------------------------

class _WordBuilderGame extends StatefulWidget {
  const _WordBuilderGame({super.key, required this.onFinish});
  final _Finish onFinish;

  @override
  State<_WordBuilderGame> createState() => _WordBuilderGameState();
}

class _WordBuilderGameState extends State<_WordBuilderGame> {
  static const _words = [
    ('CAT', '🐱'),
    ('SUN', '☀️'),
    ('TREE', '🌳'),
    ('BOOK', '📖'),
    ('HAND', '✋'),
    ('FISH', '🐟'),
    ('STAR', '⭐'),
    ('MILK', '🥛'),
    ('BIRD', '🐦'),
    ('CAKE', '🎂'),
  ];
  static const total = 6;
  final _rnd = Random();
  late final List<(String, String)> _order = [..._words]..shuffle(_rnd);
  int _round = 0;
  int _correct = 0;
  late List<String> _tiles;
  final List<int> _used = [];
  bool? _result;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  String get _word => _order[_round].$1;

  void _prepare() {
    _used.clear();
    _result = null;
    do {
      _tiles = _word.split('')..shuffle(_rnd);
    } while (_tiles.join() == _word && _word.length > 1);
  }

  void _pick(int i) {
    if (_result != null || _used.contains(i)) return;
    setState(() => _used.add(i));
    if (_used.length == _word.length) {
      final built = _used.map((j) => _tiles[j]).join();
      final ok = built == _word;
      setState(() {
        _result = ok;
        if (ok) _correct++;
      });
      Timer(Duration(milliseconds: ok ? 800 : 1100), () {
        if (!mounted) return;
        if (!ok) {
          setState(() {
            _used.clear();
            _result = null;
          });
          return;
        }
        _advance();
      });
    }
  }

  void _advance() {
    if (_round + 1 >= total) {
      widget.onFinish(_correct / total);
    } else {
      setState(() {
        _round++;
        _prepare();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final built = _used.map((j) => _tiles[j]).toList();
    final slotColor = switch (_result) {
      true => const Color(0xFF16A34A),
      false => const Color(0xFFDC2626),
      null => DeafTheme.orangeA,
    };
    return Column(
      children: [
        _RoundHeader(
          round: _round,
          total: total,
          correct: _correct,
          prompt: 'Spell the word for this picture',
        ),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(_order[_round].$2, style: const TextStyle(fontSize: 84)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  for (var i = 0; i < _word.length; i++)
                    Container(
                      width: 52,
                      height: 58,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: slotColor, width: 2.5),
                      ),
                      child: Text(
                        i < built.length ? built[i] : '',
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                ],
              ),
              if (_result == false) ...[
                const SizedBox(height: 10),
                const Text(
                  'Not quite — try again',
                  style: TextStyle(
                    color: Color(0xFFDC2626),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < _tiles.length; i++)
              SizedBox(
                width: 60,
                height: 60,
                child: Opacity(
                  opacity: _used.contains(i) ? 0.25 : 1,
                  child: _AnswerButton(
                    onTap: () => _pick(i),
                    child: Text(
                      _tiles[i],
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                onPressed: _used.isEmpty || _result != null
                    ? null
                    : () => setState(_used.removeLast),
                icon: const Icon(Icons.backspace_outlined),
                label: const Text('Undo'),
                style: TextButton.styleFrom(foregroundColor: DeafTheme.orangeB),
              ),
            ),
            Expanded(
              child: TextButton.icon(
                onPressed: _result != null ? null : _advance,
                icon: const Icon(Icons.skip_next_rounded),
                label: const Text('Skip'),
                style: TextButton.styleFrom(foregroundColor: Colors.black54),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
