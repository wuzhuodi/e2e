import 'package:flutter/material.dart';

import '../chat_client.dart';
import '../crypto.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.client, required this.peer});

  final ChatClient client;
  final String peer;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    try {
      await widget.client.send(widget.peer, text);
      _input.clear();
    } on IdentityChangedException {
      // 身份钥变化 -> 弹安全码核对
      if (!mounted) return;
      await _showIdentityChangeDialog(text);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('发送失败: $e')));
    }
  }

  /// 身份钥变化：提示核对安全码，确认后接受并重发。
  Future<void> _showIdentityChangeDialog(String originalText) async {
    final sn = widget.client.pendingSafetyNumber(widget.peer) ?? '';
    if (!mounted) return;
    final accept = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber, color: Colors.orange),
            SizedBox(width: 8),
            Text('安全码已变更'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '对方的安全码发生了变更。这可能是对方更换了设备，'
              '也可能是有人试图冒充（中间人攻击）。',
            ),
            const SizedBox(height: 12),
            const Text(
              '请通过当面、电话等可信渠道，与对方核对下面的 60 位安全码：',
            ),
            const SizedBox(height: 12),
            SelectableText(
              _format(sn),
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('已核对，信任新钥'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (accept == true) {
      try {
        await widget.client.acceptIdentityChange(widget.peer);
        // 重发原消息
        await widget.client.send(widget.peer, originalText);
        _input.clear();
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已信任新安全码')));
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('接受失败: $e')));
      }
    } else {
      widget.client.rejectIdentityChange(widget.peer);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已取消，未发送消息')));
    }
  }

  Future<void> _showSafetyNumber() async {
    try {
      final sn = await widget.client.safetyNumber(widget.peer);
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('安全码'),
          content: SelectableText(
            _format(sn),
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 15),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  String _format(String s) {
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i += 5) {
      if (i > 0) buf.write(' ');
      buf.write(s.substring(i, i + 5));
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.peer),
        actions: [
          IconButton(
            icon: const Icon(Icons.verified_user_outlined),
            tooltip: '安全码',
            onPressed: _showSafetyNumber,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListenableBuilder(
              listenable: widget.client,
              builder: (context, _) {
                final msgs = widget.client.messagesOf(widget.peer);
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(8),
                  itemCount: msgs.length,
                  itemBuilder: (context, i) {
                    final m = msgs[msgs.length - 1 - i];
                    return Align(
                      alignment: m.outgoing
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.7,
                        ),
                        decoration: BoxDecoration(
                          color: m.outgoing
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          m.text,
                          style: TextStyle(
                            color: m.outgoing
                                ? Theme.of(context).colorScheme.onPrimary
                                : null,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      decoration: const InputDecoration(
                        hintText: '输入消息',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.send), onPressed: _send),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
