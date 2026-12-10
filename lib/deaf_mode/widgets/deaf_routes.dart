import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/deaf_ui_controller.dart';

/// Pushes [page] while keeping the Deaf Mode controller available to it.
///
/// Routes are built above the widget that provides [DeafUiController], so a
/// plain `Navigator.push` would make `context.read<DeafUiController>()` throw.
Future<T?> pushDeafPage<T>(BuildContext context, Widget page) {
  final controller = context.read<DeafUiController>();
  return Navigator.of(context).push<T>(
    MaterialPageRoute<T>(
      builder: (_) => ChangeNotifierProvider<DeafUiController>.value(
        value: controller,
        child: page,
      ),
    ),
  );
}
