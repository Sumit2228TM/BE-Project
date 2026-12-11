import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../connect/connect_screen.dart';
import '../deaf_mode/deaf_mode_home.dart';
import '../services/command_service.dart';
import '../services/navigation_service.dart';
import '../services/tts_service.dart';
import '../services/voice_service.dart';
import 'eyeunlock_screen.dart';

/// Mode selection — NeuroLink home.
///
/// Cards can be tapped, or the user can say "one", "two" or "three"
/// (or "vocal", "eye", "deaf") so blind users can reach Vocal Mode hands-free.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with RouteAware {
  static const _bgTop = Color(0xFFF8FAFC);
  static const _bgBottom = Color(0xFFEEF2FF);

  late final VoiceService _voice;
  late final TtsService _tts;
  late final VoiceNavigationService _voiceNav;
  bool _visible = true;
  bool _navigating = false;

  /// Browsers only allow speech after the first tap or key press, so on the
  /// web voice control is switched on by the first interaction.
  bool _voiceArmed = !kIsWeb;
  bool _welcomed = false;

  static const _welcome =
      'Welcome to NeuroLink. Say one for Vocal Mode, two for EyeUnlock Mode, '
      'three for Deaf Mode, or four to Connect with someone.';

  /// An invite link (…/?room=4821) opens the Connect lobby once per app load.
  static bool _inviteHandled = false;

  @override
  void initState() {
    super.initState();
    _voice = context.read<VoiceService>();
    _tts = context.read<TtsService>();
    _voiceNav = context.read<VoiceNavigationService>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_openInviteLink()) return;
      if (_voiceArmed) _greetAndListen();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) {
      _voiceNav.routeObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    _voiceNav.routeObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPushNext() {
    // Another mode opened on top: release the mic and speaker for it.
    _visible = false;
    unawaited(_voice.stopListening());
    unawaited(_tts.stop());
  }

  @override
  void didPopNext() {
    _visible = true;
    _navigating = false;
    // Give the closing mode a moment to release the mic first.
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      if (mounted && _visible && _voiceArmed) {
        _greetAndListen(message: 'NeuroLink home. Say one, two, three, or four.');
      }
    });
  }

  /// Opens the Connect lobby when the app was started from an invite link.
  bool _openInviteLink() {
    if (_inviteHandled || !kIsWeb) return false;
    _inviteHandled = true;
    final code = Uri.base.queryParameters['room'];
    if (code == null || !RegExp(r'^\d{4}$').hasMatch(code)) return false;
    _openConnect(code: code);
    return true;
  }

  void _armVoiceFromGesture() {
    if (_voiceArmed) {
      // After a microphone problem (e.g. permission just granted), any tap
      // on the home screen tries again.
      if (_voice.problem.value != null) {
        _greetAndListen(message: 'Say one, two, three, or four.');
      }
      return;
    }
    setState(() => _voiceArmed = true);
    _greetAndListen();
  }

  /// Speaks the options (with the mic off so it does not hear itself), then listens.
  Future<void> _greetAndListen({String? message}) async {
    if (!_visible) return;
    final ok = await _voice.initialize();
    if (!mounted || !_visible) return;
    final text = message ?? (_welcomed ? null : _welcome);
    _welcomed = true;
    if (text != null) {
      await _voice.stopListening();
      await _tts.speak(text);
      if (!mounted || !_visible) return;
    }
    if (ok) await _voice.startConversationListening(_onSpeech);
  }

  void _onSpeech(String text, bool isFinal) {
    if (!_visible || _navigating) return;
    if (isFinal &&
        CommandService.hasPhrase(CommandService.normalize(text), 'help')) {
      _greetAndListen(message: _welcome);
      return;
    }
    final t = CommandService.normalize(text);
    bool says(List<String> words) =>
        words.any((w) => CommandService.hasPhrase(t, w));
    if (says([
      'one',
      '1',
      'won',
      'vocal',
      'vocal mode',
      'voice',
      'voice mode',
    ])) {
      _openVocal();
    } else if (says([
      'two',
      '2',
      'eye',
      'eye unlock',
      'eyeunlock',
      'eye mode',
    ])) {
      _openEyeUnlock();
    } else if (isFinal && says(['three', '3', 'tree', 'deaf', 'deaf mode'])) {
      _openDeaf();
    } else if (isFinal && says(['four', '4', 'connect', 'connect mode'])) {
      _openConnect();
    }
  }

  void _openVocal() {
    if (_navigating) return;
    _navigating = true;
    Navigator.of(context).pushNamed(VoiceNavigationService.vocalHome);
  }

  void _openEyeUnlock() {
    if (_navigating) return;
    _navigating = true;
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const EyeUnlockScreen()));
  }

  void _openDeaf() {
    if (_navigating) return;
    _navigating = true;
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const DeafModeHome()));
  }

  void _openConnect({String? code}) {
    if (_navigating) return;
    _navigating = true;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ConnectScreen(initialCode: code),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _armVoiceFromGesture(),
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_bgTop, _bgBottom],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 28,
                  ),
                  child: Column(
                    children: [
                      _BrandHeader(
                        listening: _voice.listening,
                        problem: _voice.problem,
                        armed: _voiceArmed,
                      ),
                      const SizedBox(height: 36),
                      _ModeCard(
                        number: '1',
                        numberGradient: const [
                          Color(0xFF2B65EC),
                          Color(0xFF1547D1),
                        ],
                        title: 'Vocal Mode',
                        titleColor: const Color(0xFF1547D1),
                        description:
                            'Voice-Based Interaction for Visually Impaired',
                        trailingIcon: Icons.mic,
                        trailingColor: const Color(0xFF2563EB),
                        cardTint: const Color(0xFFF8FAFF),
                        onTap: _openVocal,
                      ),
                      const SizedBox(height: 18),
                      _ModeCard(
                        number: '2',
                        numberGradient: const [
                          Color(0xFF22C55E),
                          Color(0xFF15803D),
                        ],
                        title: 'EyeUnlock Mode',
                        titleColor: const Color(0xFF15803D),
                        description:
                            'Eye Tracking & Pupil Movement for Physically Disabled',
                        trailingIcon: Icons.remove_red_eye_outlined,
                        trailingColor: const Color(0xFF16A34A),
                        cardTint: const Color(0xFFF0FDF4),
                        onTap: _openEyeUnlock,
                      ),
                      const SizedBox(height: 18),
                      _ModeCard(
                        number: '3',
                        numberGradient: const [
                          Color(0xFFF97316),
                          Color(0xFFC2410C),
                        ],
                        title: 'Deaf Mode',
                        titleColor: const Color(0xFFC2410C),
                        description:
                            'Visual & Text-Based Interaction for Deaf Users',
                        trailingIcon: Icons.back_hand_outlined,
                        trailingColor: const Color(0xFFEA580C),
                        cardTint: const Color(0xFFFFF7ED),
                        onTap: _openDeaf,
                      ),
                      const SizedBox(height: 18),
                      _ModeCard(
                        number: '4',
                        numberGradient: const [
                          Color(0xFF334155),
                          Color(0xFF0F172A),
                        ],
                        title: 'Connect',
                        titleColor: const Color(0xFF0F172A),
                        description:
                            'Talk across modes with someone on another device',
                        trailingIcon: Icons.connect_without_contact_rounded,
                        trailingColor: const Color(0xFF334155),
                        cardTint: const Color(0xFFF1F5F9),
                        onTap: _openConnect,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({
    required this.listening,
    required this.problem,
    required this.armed,
  });

  final ValueListenable<bool> listening;
  final ValueListenable<String?> problem;
  final bool armed;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF7C3AED), Color(0xFF2563EB)],
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: const Text(
            'NL',
            style: TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'NeuroLink',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: Color(0xFF0F172A),
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Choose Your Interaction Mode',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 10),
        ValueListenableBuilder<String?>(
          valueListenable: problem,
          builder: (context, issue, _) => ValueListenableBuilder<bool>(
            valueListenable: listening,
            builder: (context, on, _) {
              final String hint;
              final Color color;
              final IconData icon;
              if (issue != null) {
                hint = issue;
                color = const Color(0xFFB45309);
                icon = Icons.mic_off_rounded;
              } else if (!armed) {
                hint = 'Tap anywhere to turn on voice control';
                color = const Color(0xFF475569);
                icon = Icons.touch_app_outlined;
              } else {
                hint = on
                    ? 'Listening — say ONE, TWO, THREE or FOUR'
                    : 'Say ONE, TWO, THREE or FOUR for voice control';
                color = on ? const Color(0xFF15803D) : Colors.grey.shade600;
                icon = on ? Icons.mic : Icons.mic_none;
              }
              return AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: on && issue == null
                      ? const Color(0xFFDCFCE7)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 16, color: color),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        hint,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: color,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.number,
    required this.numberGradient,
    required this.title,
    required this.titleColor,
    required this.description,
    required this.trailingIcon,
    required this.trailingColor,
    required this.cardTint,
    required this.onTap,
  });

  final String number;
  final List<Color> numberGradient;
  final String title;
  final Color titleColor;
  final String description;
  final IconData trailingIcon;
  final Color trailingColor;
  final Color cardTint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          decoration: BoxDecoration(
            color: cardTint,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 120),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: LinearGradient(
                        colors: numberGradient,
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      number,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: titleColor,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          description,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: trailingColor,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(trailingIcon, color: Colors.white, size: 22),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
