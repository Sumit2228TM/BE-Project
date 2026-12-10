import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../controllers/vocal_controller.dart';
import '../vocal_navigation.dart';
import '../widgets/vocal_sub_header.dart';

/// Smart Control — voice hints, device toggles, bottom nav (Control active).
///
/// Device state lives in [VocalController] so voice commands ("turn on the
/// lights") and the switches always agree.
class ControlScreen extends StatelessWidget {
  const ControlScreen({super.key});

  static const _icons = <String, IconData>{
    'light': Icons.lightbulb_rounded,
    'fan': Icons.air_rounded,
    'tv': Icons.tv_rounded,
    'coffee': Icons.coffee_rounded,
  };

  static const _onColors = <String, Color>{
    'light': Color(0xFF14B8A6),
    'fan': Color(0xFF0EA5E9),
    'tv': Color(0xFF2563EB),
    'coffee': Color(0xFFB45309),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.watch<VocalController>();
    final devices = c.devices;
    return VocalSubScaffold(
      title: 'Smart Control',
      navIndex: 3,
      onNavTap: (i) => pushVocalSection(context, i),
      body: Stack(
        clipBehavior: Clip.none,
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB),
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.mic_rounded, color: Colors.white, size: 22),
                        SizedBox(width: 10),
                        Text(
                          'Try these voice commands:',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _bullet('Turn on the lights'),
                    _bullet('Start the fan'),
                    _bullet('Switch off TV'),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              for (final d in devices) ...[
                _DeviceRow(
                  name: d.name,
                  statusOn: d.on,
                  onChanged: (v) => c.setDevice(d.id, v),
                  icon: _icons[d.id] ?? Icons.devices_other_rounded,
                  iconBg: d.on
                      ? (_onColors[d.id] ?? const Color(0xFF2563EB))
                      : const Color(0xFFE5E7EB),
                  iconColor: d.on ? Colors.white : const Color(0xFF6B7280),
                ),
                const SizedBox(height: 12),
              ],
            ],
          ),
          const Positioned(right: 18, bottom: 18, child: VocalEmergencyFab()),
        ],
      ),
    );
  }

  Widget _bullet(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('• ', style: TextStyle(color: Colors.white, fontSize: 16)),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.95),
                fontSize: 15,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.name,
    required this.statusOn,
    required this.onChanged,
    required this.icon,
    required this.iconBg,
    this.iconColor = Colors.white,
  });

  final String name;
  final bool statusOn;
  final ValueChanged<bool> onChanged;
  final IconData icon;
  final Color iconBg;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => onChanged(!statusOn),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF000000),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      statusOn ? 'ON' : 'OFF',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: statusOn
                            ? const Color(0xFF16A34A)
                            : Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: statusOn,
                onChanged: onChanged,
                activeThumbColor: const Color(0xFF2563EB),
                activeTrackColor: const Color(0xFF93C5FD),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
