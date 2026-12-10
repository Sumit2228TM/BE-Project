import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../controllers/vocal_controller.dart';
import '../vocal_navigation.dart';
import '../widgets/vocal_sub_header.dart';

/// Voice Community — quick actions and active rooms, bottom nav (Community active).
class CommunityScreen extends StatelessWidget {
  const CommunityScreen({super.key});

  Future<void> _createRoom(BuildContext context) async {
    final controller = context.read<VocalController>();
    final nameCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create a voice room'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Room name',
            hintText: 'e.g. Morning Walk Club',
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (name == null || name.trim().isEmpty) return;
    await controller.createRoom(name);
  }

  Future<void> _schedule(BuildContext context) async {
    final controller = context.read<VocalController>();
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Pick a day for the voice room',
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
      helpText: 'Pick a start time',
    );
    if (time == null) return;
    await controller.scheduleSession(
      DateTime(date.year, date.month, date.day, time.hour, time.minute),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<VocalController>();
    final rooms = c.rooms;
    final upcoming = c.scheduledSessions
        .where((d) => d.isAfter(DateTime.now()))
        .toList();
    return VocalSubScaffold(
      title: 'Voice Community',
      navIndex: 4,
      onNavTap: (i) => pushVocalSection(context, i),
      body: Stack(
        clipBehavior: Clip.none,
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              Row(
                children: [
                  Expanded(
                    child: _TopActionCard(
                      icon: Icons.podcasts_rounded,
                      iconColor: const Color(0xFFF97316),
                      label: 'Create Room',
                      onTap: () => _createRoom(context),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _TopActionCard(
                      icon: Icons.calendar_month_rounded,
                      iconColor: const Color(0xFF2563EB),
                      label: 'Schedule',
                      onTap: () => _schedule(context),
                    ),
                  ),
                ],
              ),
              if (upcoming.isNotEmpty) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Scheduled',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1E3A8A),
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final d in upcoming)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.event_rounded,
                                size: 16,
                                color: Color(0xFF2563EB),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                MaterialLocalizations.of(
                                  context,
                                ).formatMediumDate(d),
                              ),
                              const Text('  ·  '),
                              Text(
                                MaterialLocalizations.of(
                                  context,
                                ).formatTimeOfDay(TimeOfDay.fromDateTime(d)),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              const Text(
                'Active Rooms',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < rooms.length; i++) ...[
                _RoomCard(
                  title: rooms[i].title,
                  subtitle: rooms[i].subtitle,
                  members: rooms[i].members,
                  joined: rooms[i].joined,
                  onJoin: () => c.toggleJoinRoom(i),
                ),
                const SizedBox(height: 14),
              ],
            ],
          ),
          const Positioned(right: 18, bottom: 18, child: VocalEmergencyFab()),
        ],
      ),
    );
  }
}

class _TopActionCard extends StatelessWidget {
  const _TopActionCard({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      elevation: 2,
      shadowColor: Colors.black26,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
          child: Column(
            children: [
              Icon(icon, size: 36, color: iconColor),
              const SizedBox(height: 10),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF111827),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({
    required this.title,
    required this.subtitle,
    required this.members,
    required this.joined,
    required this.onJoin,
  });

  final String title;
  final String subtitle;
  final int members;
  final bool joined;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF000000),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: joined
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFFFE4E6),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  joined ? 'Joined' : 'Live',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: joined
                        ? const Color(0xFF15803D)
                        : const Color(0xFFE02424),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 14, color: Color(0xFF666666)),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(
                Icons.person_outline_rounded,
                size: 18,
                color: Colors.grey.shade600,
              ),
              const SizedBox(width: 6),
              Text(
                '$members members',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              ),
              const Spacer(),
              Material(
                borderRadius: BorderRadius.circular(10),
                color: joined
                    ? const Color(0xFFE5E7EB)
                    : const Color(0xFF2563EB),
                child: InkWell(
                  onTap: onJoin,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 10,
                    ),
                    child: Text(
                      joined ? 'Leave' : 'Join',
                      style: TextStyle(
                        color: joined ? const Color(0xFF374151) : Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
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
