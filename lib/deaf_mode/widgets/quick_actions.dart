import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../connect/connect_screen.dart';
import '../../connect/connect_service.dart';
import '../screens/profile_screen.dart';
import 'deaf_routes.dart';
import 'deaf_theme.dart';

class QuickActions extends StatelessWidget {
  const QuickActions({super.key});

  void _help(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('🆘 Need help?'),
        content: const Text(
          'Show this message to someone nearby:\n\n'
          '"I am deaf or hard of hearing. Please write or type to communicate with me."\n\n'
          'Use the Smart Control tab for the emergency panel.',
          style: TextStyle(fontSize: 16, height: 1.4),
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: DeafTheme.orangeA),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _location(BuildContext context) async {
    showDialog<void>(context: context, builder: (_) => const _LocationDialog());
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '⚡ Quick Actions',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _Q(
                  icon: '🆘',
                  label: 'Help',
                  onTap: () => _help(context),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Q(
                  icon: '📍',
                  label: 'Location',
                  onTap: () => _location(context),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Q(
                  icon: '👤',
                  label: 'Profile',
                  onTap: () =>
                      pushDeafPage<void>(context, const ProfileScreen()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Q(
                  icon: '🔗',
                  label: 'Connect',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const ConnectScreen(initialMode: ConnectMode.deaf),
                    ),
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

class _Q extends StatelessWidget {
  const _Q({required this.icon, required this.label, required this.onTap});
  final String icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFFF7EE),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          height: 78,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(icon, style: const TextStyle(fontSize: 28)),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocationDialog extends StatefulWidget {
  const _LocationDialog();

  @override
  State<_LocationDialog> createState() => _LocationDialogState();
}

class _LocationDialogState extends State<_LocationDialog> {
  String? _text;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception('Location services are turned off.');
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        throw Exception('Location permission was denied.');
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      ).timeout(const Duration(seconds: 20));
      if (!mounted) return;
      setState(() {
        _text =
            'Latitude: ${p.latitude.toStringAsFixed(5)}\n'
            'Longitude: ${p.longitude.toStringAsFixed(5)}\n'
            'Accuracy: about ${p.accuracy.round()} m';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _text = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('📍 My location'),
      content: _text == null
          ? const SizedBox(
              height: 60,
              child: Center(
                child: CircularProgressIndicator(color: DeafTheme.orangeA),
              ),
            )
          : SelectableText(
              _text!,
              style: TextStyle(
                fontSize: 16,
                height: 1.5,
                color: _error ? Colors.red.shade700 : null,
              ),
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
