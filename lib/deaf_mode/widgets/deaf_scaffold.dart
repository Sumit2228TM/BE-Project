import 'package:flutter/material.dart';

import 'deaf_theme.dart';

class DeafScaffold extends StatelessWidget {
  const DeafScaffold({
    super.key,
    required this.title,
    required this.child,
    required this.index,
    required this.onTab,
    required this.onProfileTap,
    required this.onAssistantTap,
  });

  final String title;
  final Widget child;
  final int index;
  final ValueChanged<int> onTab;
  final VoidCallback onProfileTap;
  final VoidCallback onAssistantTap;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DeafTheme.bg,
      body: Column(
        children: [
          Container(
            decoration: const BoxDecoration(gradient: DeafTheme.topGradient),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
                child: Row(
                  children: [
                    _circle(
                      Icons.arrow_back_ios_new_rounded,
                      () => Navigator.of(context).maybePop(),
                      'Back',
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 36 / 2,
                        ),
                      ),
                    ),
                    _circle(
                      Icons.home_outlined,
                      () => Navigator.of(context).popUntil((r) => r.isFirst),
                      'Home',
                    ),
                    const SizedBox(width: 8),
                    _circle(Icons.person_outline, onProfileTap, 'Profile'),
                  ],
                ),
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: 70,
        selectedIndex: index,
        onDestinationSelected: onTab,
        backgroundColor: Colors.white,
        elevation: 8,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            letterSpacing: -0.2,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? const Color(0xFFE85D04)
                : Colors.black54,
          ),
        ),
        indicatorColor: const Color(0xFFFFE0CC),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'Learn',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'Communicate',
          ),
          NavigationDestination(
            icon: Icon(Icons.sports_esports_outlined),
            selectedIcon: Icon(Icons.sports_esports),
            label: 'Play',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_rounded),
            selectedIcon: Icon(Icons.tune),
            label: 'Control',
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups),
            label: 'Community',
          ),
        ],
      ),
      floatingActionButton: index == 1
          ? null
          : FloatingActionButton(
              tooltip: 'Ask NeuroBot',
              onPressed: onAssistantTap,
              backgroundColor: const Color.fromARGB(255, 234, 82, 0),
              child: const Icon(Icons.assistant, color: Colors.white),
            ),
    );
  }

  Widget _circle(IconData icon, VoidCallback onTap, String tooltip) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.25),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
