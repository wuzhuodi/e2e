import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 诊断脚本：直接通过 WebSocket 测试消息通道是否正常
/// - 两个连接：Wu 和 Shao
/// - Wu 发一条消息，看 Shao 是否能收到
Future<void> main() async {
  const base = 'https://wuzhuodi.dpdns.org';
  const wsBase = 'wss://wuzhuodi.dpdns.org';

  Future<String> login(String u, String p) async {
    final client = HttpClient();
    final req = await client.postUrl(Uri.parse('$base/api/login'));
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({'username': u, 'password': p}));
    final resp = await req.close();
    final body = await resp.transform(utf8.decoder).join();
    client.close();
    if (resp.statusCode != 200) throw Exception('login $u failed: $body');
    return jsonDecode(body)['token'] as String;
  }

  final wuToken = await login('Wu', 's1NBnq1DOlzSMajM');
  final shaoToken = await login('Shao', 'obxG7k3r0nCoYKDk');
  print('两个账号登录成功');

  // 建立 WebSocket
  final wuWs = await WebSocket.connect('$wsBase/ws?token=$wuToken');
  final shaoWs = await WebSocket.connect('$wsBase/ws?token=$shaoToken');
  print('两个 WebSocket 已连接（Wu 在线、Shao 在线）');

  // 监听 Shao 收到的消息
  final received = Completer<Map<String, dynamic>?>();
  shaoWs.listen((data) {
    print('[Shao 收到] $data');
    if (!received.isCompleted) {
      received.complete(jsonDecode(data as String) as Map<String, dynamic>);
    }
  });

  await Future.delayed(const Duration(milliseconds: 500));

  // Wu 发送消息（密文用假数据，只测通道）
  final testPayload = {
    'type': 'message',
    'to': 'Shao',
    'id': 'diag-${DateTime.now().millisecondsSinceEpoch}',
    'ciphertext': base64Encode(utf8.encode('DIAGNOSTIC_TEST_MESSAGE')),
  };
  print('[Wu 发送] $testPayload');
  wuWs.add(jsonEncode(testPayload));

  // 等待 Shao 收到
  final res = await received.future.timeout(
    const Duration(seconds: 8),
    onTimeout: () => null,
  );

  if (res != null) {
    print('\n结果: 消息通道正常，Shao 成功收到消息');
  } else {
    print('\n结果: 8 秒内 Shao 未收到消息 —— 服务端转发有问题');
  }

  await wuWs.close();
  await shaoWs.close();
  exit(res != null ? 0 : 1);
}
