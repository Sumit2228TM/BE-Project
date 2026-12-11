import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/vocal_controller.dart';
import '../services/navigation_service.dart';
import '../vocal_navigation.dart';
import '../widgets/feature_card.dart';
import '../widgets/vocal_bottom_navigation.dart';

const _vocalHeaderGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFF1E40AF), Color(0xFF3B82F6)],
);

class VocalHomeScreen extends StatefulWidget {
  const VocalHomeScreen({super.key});

  @override
  State<VocalHomeScreen> createState() => _VocalHomeScreenState();
}

class _VocalHomeScreenState extends State<VocalHomeScreen> with RouteAware {
  late final VocalController _controller;
  late final VoiceNavigationService _voiceNav;

  @override
  void initState() {
    super.initState();
    _controller = context.read<VocalController>();
    _voiceNav = context.read<VoiceNavigationService>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.initializeVoiceMode();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) _voiceNav.routeObserver.subscribe(this, route);
  }

  @override
  void didPopNext() {
    // A section screen closed and the dashboard is visible again.
    _controller.returnedToVocalHome();
  }

  @override
  void dispose() {
    _voiceNav.routeObserver.unsubscribe(this);
    // Leaving Vocal mode: release the mic and stop talking.
    _controller.suspendVoiceMode();
    super.dispose();
  }

  void _goToSection(int index) => pushVocalSection(context, index);

  void _showHistory() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (_) => ChangeNotifierProvider.value(
        value: _controller,
        child: const _HistorySheet(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final fabBottom = 24.0 + bottomPad;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      body: Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _VocalHeader(
                onBack: () => Navigator.of(context).maybePop(),
                onHome: () => Navigator.of(context).popUntil((r) => r.isFirst),
                onHistory: _showHistory,
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 176),
                  children: [
                    const _VoiceStatusCard(),
                    const SizedBox(height: 16),
                    FeatureCard(
                      gradientColors: const [
                        Color(0xFF9333EA),
                        Color(0xFF6D28D9),
                      ],
                      icon: Icons.menu_book_rounded,
                      title: 'Learn',
                      subtitle: 'Audio Courses & Podcasts',
                      onTap: () => _goToSection(0),
                    ),
                    FeatureCard(
                      gradientColors: const [
                        Color(0xFFEC4899),
                        Color(0xFFDB2777),
                      ],
                      icon: Icons.chat_bubble_rounded,
                      title: 'Communicate',
                      subtitle: 'Voice Chat & AI Assistant',
                      onTap: () => _goToSection(1),
                    ),
                    FeatureCard(
                      gradientColors: const [
                        Color(0xFF3B82F6),
                        Color(0xFF4F46E5),
                      ],
                      icon: Icons.sports_esports_rounded,
                      title: 'Games',
                      subtitle: 'Voice-Controlled Games',
                      onTap: () => _goToSection(2),
                    ),
                    FeatureCard(
                      gradientColors: const [
                        Color(0xFF14B8A6),
                        Color(0xFF0D9488),
                      ],
                      icon: Icons.tune_rounded,
                      title: 'Smart Control',
                      subtitle: 'Voice IoT Commands',
                      onTap: () => _goToSection(3),
                    ),
                    FeatureCard(
                      gradientColors: const [
                        Color(0xFFF97316),
                        Color(0xFFDC2626),
                      ],
                      icon: Icons.groups_rounded,
                      title: 'Community',
                      subtitle: 'Voice Rooms & Chat',
                      onTap: () => _goToSection(4),
                    ),
                    FeatureCard(
                      gradientColors: const [
                        Color(0xFF0F172A),
                        Color(0xFF334155),
                      ],
                      icon: Icons.connect_without_contact_rounded,
                      title: 'Connect',
                      subtitle: 'Talk with Eye & Deaf mode users',
                      onTap: () =>
                          context.read<VoiceNavigationService>().goToSection(
                            VoiceNavigationService.connect,
                            navigator: Navigator.of(context),
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Positioned(
            right: 20,
            bottom: fabBottom,
            child: _MicAndEmergencyFab(
              onMicTap: () => _controller.micPressed(),
              onEmergencyTap: () => _controller.emergencyAction(),
              listening: _controller.listening,
            ),
          ),
        ],
      ),
      bottomNavigationBar: VocalBottomNavigation(
        currentIndex: -1,
        onTap: _goToSection,
      ),
    );
  }
}

/// Shows what the app is saying / hearing so sighted helpers can follow along.
class _VoiceStatusCard extends StatelessWidget {
  const _VoiceStatusCard();

  @override
  Widget build(BuildContext context) {
    final c = context.watch<VocalController>();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: c.listening,
            builder: (context, listening, _) {
              final (label, color, icon) = c.voiceProblem != null
                  ? (
                      'Microphone problem — tap the mic to retry',
                      const Color(0xFFB45309),
                      Icons.mic_off_rounded,
                    )
                  : c.isSpeaking
                  ? (
                      'Speaking',
                      const Color(0xFF2563EB),
                      Icons.volume_up_rounded,
                    )
                  : c.isPaused
                  ? (
                      'Paused — tap the mic',
                      const Color(0xFF94A3B8),
                      Icons.mic_off_rounded,
                    )
                  : listening
                  ? ('Listening', const Color(0xFF16A34A), Icons.mic_rounded)
                  : (
                      'Starting mic…',
                      const Color(0xFF94A3B8),
                      Icons.mic_none_rounded,
                    );
              return Row(
                children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 6),
          Text(
            c.statusMessage,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: Color(0xFF334155),
              fontWeight: FontWeight.w500,
            ),
          ),
          if (c.lastHeard.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Heard: "${c.lastHeard}"',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFF64748B),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HistorySheet extends StatelessWidget {
  const _HistorySheet();

  @override
  Widget build(BuildContext context) {
    final c = context.watch<VocalController>();
    final chat = c.chatHistory;
    final commands = c.recentCommands;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            const Text(
              'History',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            const Text(
              'Recent voice commands',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 8),
            if (commands.isEmpty)
              const Text(
                'Nothing yet.',
                style: TextStyle(color: Color(0xFF94A3B8)),
              )
            else
              ...commands
                  .take(10)
                  .map(
                    (cmd) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.mic_none_rounded,
                            size: 16,
                            color: Color(0xFF64748B),
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(cmd)),
                        ],
                      ),
                    ),
                  ),
            const SizedBox(height: 20),
            const Text(
              'NeuroBot conversation',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 8),
            if (chat.isEmpty)
              const Text(
                'No messages yet. Say "Hello NeuroBot" to start.',
                style: TextStyle(color: Color(0xFF94A3B8)),
              )
            else
              ...chat.map((line) {
                final isUser = line.startsWith('User: ');
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: isUser ? 'You: ' : 'NeuroBot: ',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: isUser
                                ? const Color(0xFF2563EB)
                                : const Color(0xFF0F172A),
                          ),
                        ),
                        TextSpan(
                          text: line.replaceFirst(
                            RegExp(r'^(User|NeuroBot): '),
                            '',
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _VocalHeader extends StatelessWidget {
  const _VocalHeader({
    required this.onBack,
    required this.onHome,
    required this.onHistory,
  });

  final VoidCallback onBack;
  final VoidCallback onHome;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(gradient: _vocalHeaderGradient),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 28),
          child: Column(
            children: [
              Row(
                children: [
                  _CircleIconButton(
                    icon: Icons.arrow_back_ios_new_rounded,
                    onPressed: onBack,
                  ),
                  const Expanded(
                    child: Text(
                      'Vocal Mode',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  _CircleIconButton(
                    icon: Icons.home_outlined,
                    onPressed: onHome,
                  ),
                  const SizedBox(width: 6),
                  _CircleIconButton(
                    icon: Icons.history_rounded,
                    onPressed: onHistory,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Icon(Icons.mic_rounded, size: 56, color: Colors.white),
              const SizedBox(height: 14),
              const Text(
                'Voice Navigation Ready',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Say "HELLO NEUROBOT" to begin voice-only interaction',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.95),
                    fontSize: 13,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({required this.icon, required this.onPressed});
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.2),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    );
  }
}

class _MicAndEmergencyFab extends StatelessWidget {
  const _MicAndEmergencyFab({
    required this.onMicTap,
    required this.onEmergencyTap,
    required this.listening,
  });
  final VoidCallback onMicTap;
  final VoidCallback onEmergencyTap;
  final ValueListenable<bool> listening;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: 'Emergency',
          child: Semantics(
            button: true,
            label: 'Emergency',
            child: Material(
              elevation: 4,
              shadowColor: Colors.black26,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onEmergencyTap,
                child: Ink(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFFE53935),
                  ),
                  child: const Icon(
                    Icons.sos_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        ValueListenableBuilder<bool>(
          valueListenable: listening,
          builder: (context, on, _) => Tooltip(
            message: on
                ? 'Listening — tap to hear the options'
                : 'Start listening',
            child: Semantics(
              button: true,
              label: 'Microphone',
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: on ? const Color(0xFF22C55E) : Colors.transparent,
                    width: 3,
                  ),
                ),
                child: Material(
                  elevation: 6,
                  shadowColor: Colors.black26,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onMicTap,
                    child: Ink(
                      width: 64,
                      height: 64,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: Icon(
                        on ? Icons.mic : Icons.mic_none,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
