import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../controllers/vocal_controller.dart';
import '../screens/eyeunlock_screen.dart';
import '../services/navigation_service.dart';
import 'connect_service.dart';

/// Connect: people using different modes talk to each other from different
/// devices by joining the same room (link or 4-digit code).
///
/// This screen is the lobby (name, mode, create / join) and the text chat
/// used in Deaf mode. Vocal and EyeUnlock users are sent on to their own
/// mode after joining, where messages are spoken / eye-typed.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key, this.initialCode, this.initialMode});

  /// Room code from an invite link (…/?room=4821).
  final String? initialCode;

  /// Mode the person came from (pre-selected in the lobby).
  final ConnectMode? initialMode;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  static const _prefsName = 'connect_name';
  static const _orange = Color(0xFFF97316);
  static const _ink = Color(0xFF0F172A);

  static const List<String> _quickReplies = [
    'Hello!',
    'Yes',
    'No',
    'Please wait',
    'Thank you',
    'Can you repeat?',
    'I need help',
  ];

  late final ConnectService _connect;
  final _nameCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _msgCtrl = TextEditingController();
  final _scroll = ScrollController();
  final _msgFocus = FocusNode();
  late ConnectMode _mode;
  bool _busy = false;
  StreamSubscription<ConnectMessage>? _sub;
  ConnectMessage? _flash;
  Timer? _flashTimer;

  @override
  void initState() {
    super.initState();
    _connect = context.read<ConnectService>();
    _mode = widget.initialMode ?? ConnectMode.deaf;
    _codeCtrl.text = widget.initialCode ?? '';
    _sub = _connect.incoming.listen(_onIncoming);
    unawaited(_loadName());
  }

  Future<void> _loadName() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsName);
      if (saved != null && mounted && _nameCtrl.text.isEmpty) {
        setState(() => _nameCtrl.text = saved);
      }
    } catch (_) {}
  }

  Future<void> _saveName(String name) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsName, name);
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    _flashTimer?.cancel();
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _msgCtrl.dispose();
    _scroll.dispose();
    _msgFocus.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Lobby actions
  // ---------------------------------------------------------------------------

  Future<void> _start({required bool create}) async {
    if (_busy) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _snack('Please enter your name first.');
      return;
    }
    final code = _codeCtrl.text.trim();
    if (!create && code.isEmpty) {
      _snack('Enter the 4-digit room code, or create a new room.');
      return;
    }
    setState(() => _busy = true);
    unawaited(_saveName(name));
    final ok = create
        ? await _connect.createAndJoin(name: name, mode: _mode)
        : await _connect.join(code: code, name: name, mode: _mode);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    _continueInMode();
  }

  /// Vocal and EyeUnlock users continue in their own mode.
  void _continueInMode() {
    final nav = Navigator.of(context);
    switch (_mode) {
      case ConnectMode.deaf:
        return; // this screen becomes the chat
      case ConnectMode.vocal:
        context.read<VocalController>().requestStartSection(
          VocalSection.connect,
        );
        nav.pushReplacementNamed(VoiceNavigationService.vocalHome);
        nav.pushNamed(VoiceNavigationService.connect);
      case ConnectMode.eye:
        nav.pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => const EyeUnlockScreen(openConnect: true),
          ),
        );
    }
  }

  // ---------------------------------------------------------------------------
  // Chat actions
  // ---------------------------------------------------------------------------

  void _onIncoming(ConnectMessage m) {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    _flashTimer?.cancel();
    setState(() => _flash = m);
    _flashTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _flash = null);
    });
    _scrollToEnd();
  }

  Future<void> _send([String? text]) async {
    final t = (text ?? _msgCtrl.text).trim();
    if (t.isEmpty) return;
    if (text == null) _msgCtrl.clear();
    final ok = await _connect.send(t);
    if (!ok && text == null && mounted) _msgCtrl.text = t;
    _scrollToEnd();
    if (text == null) _msgFocus.requestFocus();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _copy(String text, String what) async {
    await Clipboard.setData(ClipboardData(text: text));
    _snack('$what copied');
  }

  Future<void> _leave() async {
    await _connect.leave();
    if (mounted) Navigator.of(context).maybePop();
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConnectService>();
    final inRoom = c.inRoom;
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        backgroundColor: _ink,
        foregroundColor: Colors.white,
        title: Text(inRoom ? 'Connect · Room ${c.roomCode}' : 'Connect'),
        actions: [
          if (inRoom)
            TextButton.icon(
              onPressed: _leave,
              icon: const Icon(Icons.logout_rounded, color: Colors.white),
              label: const Text('Leave', style: TextStyle(color: Colors.white)),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: inRoom ? _buildChat(c) : _buildLobby(c),
          ),
        ),
      ),
    );
  }

  Widget _buildLobby(ConnectService c) {
    final invited = (widget.initialCode ?? '').isNotEmpty;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          invited
              ? 'You were invited to room ${widget.initialCode}'
              : 'Talk across modes',
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            color: _ink,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Two people on different devices join one room. A Vocal user speaks, '
          'an EyeUnlock user types with the eyes, a Deaf user types and reads — '
          'NeuroLink turns every message into each person\'s own medium.',
          style: TextStyle(fontSize: 15, color: Color(0xFF475569), height: 1.4),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _nameCtrl,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Your name',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.person_outline),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'I am using',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        const SizedBox(height: 8),
        for (final m in ConnectMode.values) _modeTile(m),
        const SizedBox(height: 14),
        if (c.error != null) ...[
          _errorBox(c.error!),
          const SizedBox(height: 12),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _codeCtrl,
                keyboardType: TextInputType.number,
                maxLength: 4,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Room code',
                  hintText: '4 digits',
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
                onSubmitted: (_) => _start(create: false),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 56,
              child: FilledButton.icon(
                onPressed: _busy ? null : () => _start(create: false),
                icon: const Icon(Icons.login_rounded),
                label: const Text('Join room'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text('or', style: TextStyle(color: Colors.grey.shade600)),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _orange),
            onPressed: _busy ? null : () => _start(create: true),
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.add_link_rounded),
            label: const Text('Create a new room and get a link'),
          ),
        ),
        if (!c.isAvailable) ...[
          const SizedBox(height: 16),
          _errorBox(
            'Connect works when NeuroLink is opened from its server link '
            '(start it with start_neurolink.ps1).',
          ),
        ],
      ],
    );
  }

  Widget _modeTile(ConnectMode m) {
    final selected = _mode == m;
    final (icon, color) = _modeStyle(m);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? color.withValues(alpha: 0.12) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => _mode = m),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? color : const Color(0xFFE2E8F0),
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: color,
                  child: Icon(icon, color: Colors.white),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.label,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        m.medium,
                        style: const TextStyle(color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: selected ? color : Colors.grey,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChat(ConnectService c) {
    final link = c.shareLink;
    final others = c.others;
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      others.isEmpty
                          ? 'Waiting for someone to join room ${c.roomCode}…'
                          : 'In this room',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  _statusDot(c.status),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final m in c.members) _memberChip(m, m.id == c.memberId),
                ],
              ),
              if (link != null) ...[
                const SizedBox(height: 10),
                _linkRow(
                  c.sharingFromLocalhost && c.lanShareLinks.isNotEmpty
                      ? c.lanShareLinks.first
                      : link,
                  c.roomCode!,
                ),
                if (c.sharingFromLocalhost)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      c.lanShareLinks.isEmpty
                          ? 'This laptop opened NeuroLink via "localhost". Give the other '
                                'laptop the network link printed by start_neurolink.ps1.'
                          : 'Works for laptops on the same Wi-Fi. For anywhere, use the '
                                'https link printed by start_neurolink.ps1.',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        if (_flash != null) _flashBanner(_flash!),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            itemCount: c.messages.length,
            itemBuilder: (context, i) {
              final m = c.messages[i];
              return _bubble(m, mine: m.memberId == c.memberId);
            },
          ),
        ),
        if (c.error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _errorBox(c.error!, onClose: c.clearError),
          ),
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final q in _quickReplies)
                Padding(
                  padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
                  child: ActionChip(label: Text(q), onPressed: () => _send(q)),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _msgCtrl,
                  focusNode: _msgFocus,
                  autofocus: true,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: 'Type a message…',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: _orange,
                  minimumSize: const Size(52, 52),
                ),
                onPressed: _send,
                icon: const Icon(Icons.send_rounded),
                tooltip: 'Send',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _linkRow(String link, String code) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.link_rounded, size: 18, color: Color(0xFF475569)),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              link,
              maxLines: 1,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          TextButton(
            onPressed: () => _copy(link, 'Link'),
            child: const Text('Copy link'),
          ),
          TextButton(
            onPressed: () => _copy(code, 'Room code'),
            child: Text('Code $code'),
          ),
        ],
      ),
    );
  }

  Widget _statusDot(ConnectStatus s) {
    final (color, text) = switch (s) {
      ConnectStatus.connected => (const Color(0xFF16A34A), 'Live'),
      ConnectStatus.reconnecting => (const Color(0xFFF59E0B), 'Reconnecting…'),
      ConnectStatus.joining => (const Color(0xFF3B82F6), 'Joining…'),
      _ => (const Color(0xFF94A3B8), 'Offline'),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      ],
    );
  }

  Widget _memberChip(ConnectMember m, bool me) {
    final (icon, color) = _modeStyle(m.mode);
    return Chip(
      avatar: Icon(icon, size: 18, color: color),
      label: Text(
        '${m.name}${me ? ' (you)' : ''} · ${m.mode.label.replaceAll(' Mode', '')}'
        '${m.online ? '' : ' · away'}',
      ),
      side: BorderSide(color: color.withValues(alpha: 0.5)),
      backgroundColor: Colors.white,
    );
  }

  Widget _flashBanner(ConnectMessage m) {
    final (icon, color) = _modeStyle(m.mode);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 12),
        ],
      ),
      child: Row(
        children: [
          Icon(m.system ? Icons.info_outline : icon, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              m.system ? m.text : '${m.name}: ${m.text}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(ConnectMessage m, {required bool mine}) {
    if (m.system) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Center(
          child: Text(
            m.text,
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
          ),
        ),
      );
    }
    final (icon, color) = _modeStyle(m.mode);
    final time =
        '${m.time.hour.toString().padLeft(2, '0')}:${m.time.minute.toString().padLeft(2, '0')}';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 5),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: mine ? _orange : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: mine ? null : Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!mine)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15, color: color),
                    const SizedBox(width: 5),
                    Text(
                      '${m.name} · ${m.mode.label}',
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              Text(
                m.text,
                style: TextStyle(
                  fontSize: 18,
                  color: mine ? Colors.white : _ink,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                time,
                style: TextStyle(
                  fontSize: 11,
                  color: mine ? Colors.white70 : const Color(0xFF94A3B8),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorBox(String text, {VoidCallback? onClose}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFDC2626)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: const TextStyle(color: Color(0xFF991B1B))),
          ),
          if (onClose != null)
            IconButton(
              onPressed: onClose,
              icon: const Icon(Icons.close, size: 18),
            ),
        ],
      ),
    );
  }

  static (IconData, Color) _modeStyle(ConnectMode m) => switch (m) {
    ConnectMode.vocal => (Icons.record_voice_over_rounded, const Color(0xFF2563EB)),
    ConnectMode.eye => (Icons.visibility_rounded, const Color(0xFF16A34A)),
    ConnectMode.deaf => (Icons.sign_language_rounded, const Color(0xFFEA580C)),
  };
}
