import 'dart:convert';

import 'package:http/http.dart' as http;

/// 服务端 HTTP 客户端：登录、公钥包上传/获取。
class Api {
  Api(this.base, this.token);

  final String base;
  final String token;

  static Future<Api> login(String base, String username, String password) async {
    final resp = await http.post(
      Uri.parse('$base/api/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'username': username, 'password': password}),
    );
    if (resp.statusCode != 200) {
      throw Exception('登录失败 HTTP ${resp.statusCode}: ${resp.body}');
    }
    final token = jsonDecode(resp.body)['token'] as String;
    return Api(base, token);
  }

  Map<String, String> get _auth => {'Authorization': 'Bearer $token'};

  Future<void> uploadKeys(Map<String, dynamic> bundle) async {
    final resp = await http.post(
      Uri.parse('$base/api/keys'),
      headers: {..._auth, 'Content-Type': 'application/json'},
      body: jsonEncode(bundle),
    );
    if (resp.statusCode != 200) {
      throw Exception('上传公钥失败 HTTP ${resp.statusCode}: ${resp.body}');
    }
  }

  Future<Map<String, dynamic>> fetchKeys(String username) async {
    final resp = await http.get(
      Uri.parse('$base/api/keys/$username'),
      headers: _auth,
    );
    if (resp.statusCode != 200) {
      throw Exception('获取 $username 公钥失败 HTTP ${resp.statusCode}: ${resp.body}');
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  /// 获取所有已上传公钥包的用户（会话列表用）。
  /// 第一版：服务器暂不提供用户列表接口，直接返回空，由上层维护已知联系人。
  Future<List<String>> listUsers() async => const [];
}
