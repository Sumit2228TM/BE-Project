import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/deaf_ui_controller.dart';
import '../widgets/deaf_theme.dart';

class CommunicateScreen extends StatefulWidget {
  const CommunicateScreen({super.key});

  @override
  State<CommunicateScreen> createState() => _CommunicateScreenState();
}

class _CommunicateScreenState extends State<CommunicateScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  int _lastCount = -1;

  static const _emojis = ['👍', '❤️', '😊', '🎉', '👋', '🤟', '💯'];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final c = context.read<DeafUiController>();
    _input.clear();
    if (c.aiMode) {
      await c.sendAi(text);
    } else {
      await c.sendChat(text);
    }
  }

  void _insertEmoji(String e) {
    final sel = _input.selection;
    final text = _input.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final updated = text.replaceRange(start, end, e);
    _input.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + e.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<DeafUiController>();
    final ai = c.aiMode;
    final messages = ai ? c.aiChat : c.chat;
    final count =
        messages.length + (ai && c.aiThinking ? 1 : 0) + (ai ? 1000 : 0);
    if (count != _lastCount) {
      _lastCount = count;
      _scrollToEnd();
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: _tab('💬 Text Chat', !ai, () => c.setAiMode(false)),
                  ),
                ),
                Expanded(
                  child: _tab('🤖 AI Assistant', ai, () => c.setAiMode(true)),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              ...messages.map(
                (m) => Align(
                  alignment: m.isUser
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    constraints: const BoxConstraints(
                      minHeight: 48,
                      maxWidth: 260,
                    ),
                    decoration: BoxDecoration(
                      color: m.isUser
                          ? DeafTheme.orangeA
                          : const Color(0xFFE5E7EB),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: m.isUser
                          ? CrossAxisAlignment.end
                          : CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!m.isUser)
                          Text(
                            m.sender,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: DeafTheme.orangeB,
                            ),
                          ),
                        Text(
                          m.message,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.35,
                            color: m.isUser ? Colors.white : Colors.black87,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          m.time,
                          style: TextStyle(
                            fontSize: 11,
                            color: m.isUser ? Colors.white70 : Colors.black45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (ai && c.aiThinking)
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: DeafTheme.orangeA,
                          ),
                        ),
                        SizedBox(width: 8),
                        Text('NeuroBot is typing…'),
                      ],
                    ),
                  ),
                ),
              if (!ai)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      for (final e in _emojis)
                        InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => _insertEmoji(e),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Text(
                              e,
                              style: const TextStyle(fontSize: 22),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: ai
                        ? 'Ask NeuroBot anything...'
                        : 'Type your message...',
                    hintStyle: const TextStyle(
                      color: Color.fromARGB(221, 231, 57, 13),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    border: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(26)),
                    ),
                    enabledBorder: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(26)),
                      borderSide: BorderSide(color: Color(0xFFF5C9A8)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                customBorder: const CircleBorder(),
                onTap: _send,
                child: const CircleAvatar(
                  radius: 24,
                  backgroundColor: DeafTheme.orangeA,
                  child: Icon(Icons.send, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tab(String text, bool selected, VoidCallback tap) {
    return Material(
      color: selected ? DeafTheme.orangeA : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 48,
          child: Center(
            child: Text(
              text,
              style: TextStyle(
                color: selected ? Colors.white : Colors.black87,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
