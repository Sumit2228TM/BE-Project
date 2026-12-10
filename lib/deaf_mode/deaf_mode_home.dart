import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/ai_service.dart';
import 'controllers/deaf_ui_controller.dart';
import 'screens/community_screen.dart';
import 'screens/communicate_screen.dart';
import 'screens/control_screen.dart';
import 'screens/learn_screen.dart';
import 'screens/play_screen.dart';
import 'screens/profile_screen.dart';
import 'services/deaf_ui_data_service.dart';
import 'widgets/deaf_routes.dart';
import 'widgets/deaf_scaffold.dart';
import 'widgets/deaf_theme.dart';

class DeafModeHome extends StatefulWidget {
  const DeafModeHome({super.key});

  @override
  State<DeafModeHome> createState() => _DeafModeHomeState();
}

class _DeafModeHomeState extends State<DeafModeHome> {
  int index = 0;
  late final DeafUiController controller;

  @override
  void initState() {
    super.initState();
    controller = DeafUiController(
      DeafUiDataService(),
      aiService: context.read<AiService>(),
    )..initialize();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const LearnScreen(),
      const CommunicateScreen(),
      const PlayScreen(),
      const ControlScreen(),
      const CommunityScreen(),
    ];
    final titles = [
      'Deaf Mode',
      'Communicate',
      'Games',
      'Smart Control',
      'Community',
    ];
    return ChangeNotifierProvider.value(
      value: controller,
      child: Builder(
        builder: (context) {
          final c = context.watch<DeafUiController>();
          if (c.loading) {
            return const Scaffold(
              backgroundColor: DeafTheme.bg,
              body: Center(
                child: CircularProgressIndicator(color: DeafTheme.orangeA),
              ),
            );
          }
          if (c.error != null) {
            return Scaffold(
              backgroundColor: DeafTheme.bg,
              appBar: AppBar(title: const Text('Deaf Mode')),
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(c.error!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: c.initialize,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          return DeafScaffold(
            title: titles[index],
            index: index,
            onTab: (i) => setState(() => index = i),
            onProfileTap: () =>
                pushDeafPage<void>(context, const ProfileScreen()),
            onAssistantTap: () {
              c.setAiMode(true);
              setState(() => index = 1);
            },
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: KeyedSubtree(key: ValueKey(index), child: pages[index]),
            ),
          );
        },
      ),
    );
  }
}
