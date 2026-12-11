import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../connect/connect_service.dart';
import '../controllers/vocal_controller.dart';
import '../vocal_navigation.dart';
import '../widgets/vocal_bottom_navigation.dart';
import '../widgets/vocal_sub_header.dart';

/// Vocal Mode · Connect: everything is done by voice ("create room",
/// "join room 4 8 2 1", then just speak). The screen shows the same for a
/// sighted helper and offers buttons as a fallback.
class VocalConnectScreen extends StatefulWidget {
  const VocalConnectScreen({super.key});

  @override
  State<VocalConnectScreen> createState() => _VocalConnectScreenState();
}

class _VocalConnectScreenState extends State<VocalConnectScreen> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<VocalController>().enterSection(VocalSection.connect);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _askCode(VocalController controller) async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Join a room'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: '4-digit room code'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Join'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (code != null && code.trim().length == 4) {
      await controller.connectJoinRoom(code.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<VocalController>();
    final c = context.watch<ConnectService>();
    final messages = c.messages;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: const VocalSubHeader(title: 'Connect'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const VocalStatusStrip(),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)],
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: c.inRoom
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Room ${c.roomCode}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        c.others.isEmpty
                            ? 'Waiting for someone to join…'
                            : 'With ${c.others.map((m) => '${m.name} (${m.mode.label})').join(', ')}',
                        style: const TextStyle(color: Colors.white70),
                      ),
                      if (c.shareLink != null) ...[
                        const SizedBox(height: 8),
                        SelectableText(
                          c.lanShareLinks.isNotEmpty
                              ? c.lanShareLinks.first
                              : c.shareLink!,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ],
                  )
                : const Text(
                    'Say "create room" to get a code, or "join room" and the '
                    '4-digit code. Then just speak — your words are sent, and '
                    'replies are read aloud.',
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
          ),
          Expanded(
            child: messages.isEmpty
                ? const Center(
                    child: Text(
                      'Messages appear here',
                      style: TextStyle(color: Color(0xFF94A3B8)),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: messages.length,
                    itemBuilder: (context, i) {
                      final m = messages[i];
                      final mine = m.memberId == c.memberId;
                      if (m.system) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Center(
                            child: Text(
                              m.text,
                              style: const TextStyle(color: Color(0xFF64748B)),
                            ),
                          ),
                        );
                      }
                      return Align(
                        alignment: mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(12),
                          constraints: const BoxConstraints(maxWidth: 480),
                          decoration: BoxDecoration(
                            color: mine
                                ? const Color(0xFF2563EB)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            mine ? m.text : '${m.name}: ${m.text}',
                            style: TextStyle(
                              fontSize: 17,
                              color: mine ? Colors.white : const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              children: c.inRoom
                  ? [
                      OutlinedButton.icon(
                        onPressed: controller.connectLeaveRoom,
                        icon: const Icon(Icons.logout_rounded),
                        label: const Text('Leave room'),
                      ),
                    ]
                  : [
                      FilledButton.icon(
                        onPressed: controller.connectCreateRoom,
                        icon: const Icon(Icons.add_link_rounded),
                        label: const Text('Create room'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _askCode(controller),
                        icon: const Icon(Icons.login_rounded),
                        label: const Text('Join with code'),
                      ),
                    ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: VocalBottomNavigation(
        currentIndex: -1,
        onTap: (i) => pushVocalSection(context, i),
      ),
    );
  }
}
