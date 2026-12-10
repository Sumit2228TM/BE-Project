import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/deaf_ui_controller.dart';
import '../widgets/deaf_theme.dart';

class _Story {
  const _Story(this.name, this.emoji, this.text, this.color);
  final String name;
  final String emoji;
  final String text;
  final Color color;
}

const _stories = <_Story>[
  _Story(
    'Jane',
    '👩',
    'Learned 50 new signs this month! Practice a little every day — it adds up. 🎉',
    Color(0xFFFF7A1A),
  ),
  _Story(
    'John',
    '👨',
    'Our ASL circle meets every Saturday. New members are always welcome! 🤟',
    Color(0xFF2563EB),
  ),
  _Story(
    'Jennie',
    '👱',
    'Tip: turn on live captions in video calls — it makes meetings so much easier. 💬',
    Color(0xFF16A34A),
  ),
  _Story(
    'Alex',
    '👦',
    'Finished the Technology Skills course today. On to the next one! 💻',
    Color(0xFF9333EA),
  ),
  _Story(
    'Shruti',
    '👩',
    'Shared my first painting in the Visual Art room. Thank you for the kind words! 🎨',
    Color(0xFFE11D48),
  ),
];

class CommunityScreen extends StatelessWidget {
  const CommunityScreen({super.key});

  Future<void> _createRoom(BuildContext context) async {
    final c = context.read<DeafUiController>();
    final title = TextEditingController();
    final desc = TextEditingController();
    const emojis = ['💬', '🤟', '🎨', '💻', '📚', '⚽', '🎮', '🌱'];
    var emoji = emojis.first;
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Create New Room'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: title,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Room name'),
                ),
                TextField(
                  controller: desc,
                  decoration: const InputDecoration(
                    labelText: 'What is it about? (optional)',
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in emojis)
                      ChoiceChip(
                        label: Text(e, style: const TextStyle(fontSize: 18)),
                        selected: e == emoji,
                        selectedColor: const Color(0xFFFFD8BF),
                        onSelected: (_) => setLocal(() => emoji = e),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: DeafTheme.orangeA),
              onPressed: () {
                if (title.text.trim().isEmpty) return;
                Navigator.of(ctx).pop(true);
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (created == true) {
      await c.createRoom(title.text.trim(), desc.text.trim(), emoji);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Room "${title.text.trim()}" created — you are the host.',
            ),
          ),
        );
      }
    }
    title.dispose();
    desc.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<DeafUiController>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Container(
          decoration: BoxDecoration(
            gradient: DeafTheme.topGradient,
            borderRadius: BorderRadius.circular(20),
          ),
          padding: const EdgeInsets.all(16),
          child: const Text(
            'Your Community',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          '📸 Community Stories',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < _stories.length; i++)
              _StoryAvatar(
                story: _stories[i],
                onTap: () => showDialog<void>(
                  context: context,
                  barrierColor: Colors.black87,
                  builder: (_) => _StoryViewer(stories: _stories, start: i),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Material(
          color: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              gradient: DeafTheme.topGradient,
              borderRadius: BorderRadius.circular(20),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _createRoom(context),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_circle_outline_rounded, color: Colors.white),
                    SizedBox(width: 8),
                    Text(
                      'Create New Room',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Rooms',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        const SizedBox(height: 8),
        ...c.rooms.map(
          (r) => Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: Colors.deepOrange,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.all(10),
                  child: Text(r.emoji, style: const TextStyle(fontSize: 30)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.title,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        r.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.black54),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(
                            Icons.people_alt_outlined,
                            size: 15,
                            color: Colors.black54,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${r.members}',
                            style: const TextStyle(fontSize: 13),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Color(0xFF22C55E),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${r.online} online',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 40,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () =>
                        context.read<DeafUiController>().toggleJoinRoom(r),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      decoration: BoxDecoration(
                        gradient: r.joined ? null : DeafTheme.topGradient,
                        color: r.joined ? const Color(0xFFE5E7EB) : null,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                      child: Text(
                        r.joined ? 'Joined ✓' : 'Join',
                        style: TextStyle(
                          color: r.joined ? Colors.black87 : Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StoryAvatar extends StatelessWidget {
  const _StoryAvatar({required this.story, required this.onTap});
  final _Story story;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(2.5),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: DeafTheme.topGradient,
              ),
              child: CircleAvatar(
                radius: 24,
                backgroundColor: const Color(0xFFFFE8D6),
                child: Text(story.emoji, style: const TextStyle(fontSize: 24)),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              story.name,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: Colors.deepOrange,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen story viewer: tap the right side for next, left for previous;
/// advances by itself after a few seconds.
class _StoryViewer extends StatefulWidget {
  const _StoryViewer({required this.stories, required this.start});
  final List<_Story> stories;
  final int start;

  @override
  State<_StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends State<_StoryViewer>
    with SingleTickerProviderStateMixin {
  late int _index = widget.start;
  late final AnimationController _progress =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _go(1);
        })
        ..forward();

  void _go(int delta) {
    final next = _index + delta;
    if (next < 0) {
      _progress.forward(from: 0);
      return;
    }
    if (next >= widget.stories.length) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _index = next);
    _progress.forward(from: 0);
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.stories[_index];
    return Dialog.fullscreen(
      backgroundColor: story.color,
      child: SafeArea(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final w = MediaQuery.sizeOf(context).width;
            _go(d.globalPosition.dx < w / 3 ? -1 : 1);
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    for (var i = 0; i < widget.stories.length; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: AnimatedBuilder(
                              animation: _progress,
                              builder: (_, _) => LinearProgressIndicator(
                                minHeight: 3,
                                value: i < _index
                                    ? 1
                                    : (i == _index ? _progress.value : 0),
                                backgroundColor: Colors.white30,
                                valueColor: const AlwaysStoppedAnimation(
                                  Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: Colors.white24,
                      child: Text(
                        story.emoji,
                        style: const TextStyle(fontSize: 20),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        story.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Text(
                        story.text,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          height: 1.35,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
                const Text(
                  'Tap to continue',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
