import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'services/navigation_service.dart';

/// Opens the Vocal Mode section that matches [index] (0–4) using named routes.
/// Switching between sections replaces the current one instead of stacking screens.
void pushVocalSection(BuildContext context, int index) {
  final route = VoiceNavigationService
      .sections[index.clamp(0, VoiceNavigationService.sections.length - 1)];
  context.read<VoiceNavigationService>().goToSection(
    route,
    navigator: Navigator.of(context),
  );
}
