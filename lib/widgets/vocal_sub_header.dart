import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/vocal_controller.dart';
import '../services/navigation_service.dart';
import 'vocal_bottom_navigation.dart';

/// Blue gradient top bar with back, title, home, and refresh — used on Vocal sub-screens.
class VocalSubHeader extends StatelessWidget implements PreferredSizeWidget {
  const VocalSubHeader({super.key, required this.title});

  final String title;

  static const _gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)],
  );

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: _gradient),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Vocal home',
                onPressed: () {
                  context.read<VoiceNavigationService>().popToVocalHome(
                    navigator: Navigator.of(context),
                  );
                },
                icon: Icon(
                  Icons.home_outlined,
                  color: Colors.white.withValues(alpha: 0.95),
                  size: 24,
                ),
              ),
              IconButton(
                tooltip: 'Repeat instructions',
                onPressed: () => context.read<VocalController>().micPressed(),
                icon: Icon(
                  Icons.refresh_rounded,
                  color: Colors.white.withValues(alpha: 0.95),
                  size: 26,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Standard red SOS FAB used on Vocal sub-screens.
class VocalEmergencyFab extends StatelessWidget {
  const VocalEmergencyFab({super.key});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Emergency',
      child: Material(
        elevation: 5,
        shadowColor: Colors.black26,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => context.read<VocalController>().emergencyAction(),
          child: Ink(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFFE53935),
            ),
            child: const Icon(Icons.sos_rounded, color: Colors.white, size: 26),
          ),
        ),
      ),
    );
  }
}

/// Scaffold with [VocalSubHeader] and [VocalBottomNavigation] for Vocal sub-flows.
class VocalSubScaffold extends StatefulWidget {
  const VocalSubScaffold({
    super.key,
    required this.title,
    required this.navIndex,
    required this.onNavTap,
    required this.body,
  });

  final String title;
  final int navIndex;
  final ValueChanged<int> onNavTap;
  final Widget body;

  @override
  State<VocalSubScaffold> createState() => _VocalSubScaffoldState();
}

class _VocalSubScaffoldState extends State<VocalSubScaffold> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final section = switch (widget.navIndex) {
        0 => VocalSection.learn,
        1 => VocalSection.communicate,
        2 => VocalSection.play,
        3 => VocalSection.control,
        4 => VocalSection.community,
        _ => VocalSection.home,
      };
      context.read<VocalController>().enterSection(section);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: VocalSubHeader(title: widget.title),
      body: Column(
        children: [
          const VocalStatusStrip(),
          Expanded(child: widget.body),
        ],
      ),
      bottomNavigationBar: VocalBottomNavigation(
        currentIndex: widget.navIndex,
        onTap: (i) {
          if (i != widget.navIndex) widget.onNavTap(i);
        },
      ),
    );
  }
}

/// One-line live status: what the app is saying and whether the mic is on.
class VocalStatusStrip extends StatelessWidget {
  const VocalStatusStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<VocalController>();
    return ValueListenableBuilder<bool>(
      valueListenable: c.listening,
      builder: (context, listening, _) {
        final speaking = c.isSpeaking;
        final problem = c.voiceProblem != null;
        final color = problem
            ? const Color(0xFFB45309)
            : speaking
            ? const Color(0xFF2563EB)
            : listening
            ? const Color(0xFF16A34A)
            : const Color(0xFF94A3B8);
        final icon = problem
            ? Icons.mic_off_rounded
            : speaking
            ? Icons.volume_up_rounded
            : listening
            ? Icons.mic_rounded
            : (c.isPaused ? Icons.mic_off_rounded : Icons.mic_none_rounded);
        return Material(
          color: Colors.white,
          child: InkWell(
            onTap: c.micPressed,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
              ),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: Text(
                        (!speaking &&
                                c.heardFresh &&
                                c.lastHeard.isNotEmpty &&
                                !problem)
                            ? 'Heard: "${c.lastHeard}"'
                            : c.statusMessage,
                        key: ValueKey(
                          '${c.statusMessage}|${c.lastHeard}|$listening',
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
