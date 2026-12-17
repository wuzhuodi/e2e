import 'package:flutter/material.dart';

import '../chat_client.dart';
import 'chat_page.dart';
import 'settings_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.client});

  final ChatClient client;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Future<void> _newChat() async {
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final ctrl = TextEditingController();
        return AlertDialog(
          title: const Text('新聊天'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: '对方用户名'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('确定'),
            ),
          ],
        );
      },
    );
    if (name != null && name.isNotEmpty) {
      widget.client.addContact(name);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.client,
      builder: (context, _) {
        final contacts = widget.client.contacts;
        return Scaffold(
          appBar: AppBar(
            title: Text(widget.client.username),
            actions: [
              IconButton(
                icon: const Icon(Icons.settings),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SettingsPage(client: widget.client),
                  ),
                ),
              ),
            ],
          ),
          body: contacts.isEmpty
              ? const Center(child: Text('暂无会话，点右下角 + 开始新聊天'))
              : ListView.builder(
                  itemCount: contacts.length,
                  itemBuilder: (context, i) {
                    final peer = contacts[i];
                    final msgs = widget.client.messagesOf(peer);
                    final last = msgs.isEmpty ? '' : msgs.last.previewText;
                    return ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.person)),
                      title: Text(peer),
                      subtitle: Text(
                        last,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatPage(
                            client: widget.client,
                            peer: peer,
                          ),
                        ),
                      ),
                    );
                  },
                ),
          floatingActionButton: FloatingActionButton(
            onPressed: _newChat,
            child: const Icon(Icons.add),
          ),
        );
      },
    );
  }
}
