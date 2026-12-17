import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../chat_client.dart';
import '../crypto.dart';
import '../image_utils.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.client, required this.peer});

  final ChatClient client;
  final String peer;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  final _picker = ImagePicker();
  bool _sendingImage = false;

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
      await _showIdentityChangeDialog(
        retrySend: () => widget.client.send(widget.peer, text),
        onSuccess: _input.clear,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('发送失败: $e')));
    }
  }

  Future<ImageSource?> _chooseImageSource() async {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      return showModalBottomSheet<ImageSource>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('从相册选择'),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: const Text('拍照'),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
            ],
          ),
        ),
      );
    }
    return ImageSource.gallery;
  }

  Future<void> _pickAndSendImage() async {
    if (_sendingImage) return;
    final source = await _chooseImageSource();
    if (source == null || !mounted) return;

    XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('选择图片失败: $e')));
      return;
    }
    if (picked == null || !mounted) return;

    setState(() => _sendingImage = true);
    try {
      final rawBytes = await picked.readAsBytes();
      final prepared = await prepareImageForSending(
        rawBytes,
        filename: picked.name,
      );
      try {
        await widget.client.sendImage(
          widget.peer,
          prepared.bytes,
          mime: prepared.mime,
          name: prepared.name,
        );
      } on IdentityChangedException {
        if (!mounted) return;
        await _showIdentityChangeDialog(
          retrySend: () => widget.client.sendImage(
            widget.peer,
            prepared.bytes,
            mime: prepared.mime,
            name: prepared.name,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('发送图片失败: $e')));
    } finally {
      if (mounted) setState(() => _sendingImage = false);
    }
  }

  /// 身份钥变化：提示核对安全码，确认后接受并重发。
  Future<void> _showIdentityChangeDialog({
    required Future<void> Function() retrySend,
    VoidCallback? onSuccess,
  }) async {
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
        await retrySend();
        onSuccess?.call();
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
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.7,
                        ),
                        decoration: BoxDecoration(
                          color: m.isImage
                              ? Colors.transparent
                              : m.outgoing
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        padding: m.isImage
                            ? EdgeInsets.zero
                            : const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                        child: m.isImage
                            ? GestureDetector(
                                onTap: () => _showImagePreview(m.imageBytes!),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 240,
                                      maxHeight: 300,
                                    ),
                                    child: Image.memory(
                                      m.imageBytes!,
                                      fit: BoxFit.cover,
                                      gaplessPlayback: true,
                                    ),
                                  ),
                                ),
                              )
                            : Text(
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
                  IconButton(
                    icon: _sendingImage
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.image_outlined),
                    tooltip: '发送图片',
                    onPressed: _sendingImage ? null : _pickAndSendImage,
                  ),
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

  void _showImagePreview(Uint8List bytes) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: Image.memory(bytes),
              ),
            ),
            Positioned(
              top: 16,
              right: 16,
              child: SafeArea(
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 28),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
