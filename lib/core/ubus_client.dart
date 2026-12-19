import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// iStoreOS / OpenWrt 的 LuCI ubus JSON-RPC 客户端。
///
/// 登录：POST /ubus  {"jsonrpc":"2.0","id":1,"method":"call",
///   "params":["00000000000000000000000000000000","session","login",
///             {"username":"root","password":"..."}]}
/// 得到 sid 后，所有 ubus call 用 sid 替换第一参数。
/// sid 失效返回 -32002，自动重新登录并重放一次。
class UbusException implements Exception {
  UbusException(this.message, {this.code});
  final String message;
  final int? code;
  @override
  String toString() => message;
}

class UbusClient {
  UbusClient({
    required this.host,
    required this.username,
    required this.password,
    this.port = 80,
    this.secure = false,
    this.timeout = const Duration(seconds: 8),
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String host;
  final String username;
  final String password;
  final int port;
  final bool secure;
  final Duration timeout;
  final http.Client _client;

  String? _sid;
  int _id = 1;
  Future<String>? _loginFuture;

  String get baseUrl => '${secure ? 'https' : 'http'}://$host:$port';

  /// 当前登录会话 sid（供内嵌 LuCI 网页复用登录态）。
  String? get sessionId => _sid;

  /// 无端口的站点根地址，供内嵌网页使用（LuCI 网页通常走 80/443）。
  String get webBaseUrl => '${secure ? 'https' : 'http'}://$host';

  /// 连接并登录，失败抛 [UbusException]。
  Future<void> connect() async {
    _sid = null;
    _sid = await _login();
  }

  Future<String> _login() async {
    final body = <String, dynamic>{
      'jsonrpc': '2.0',
      'id': _nextId(),
      'method': 'call',
      'params': [
        '00000000000000000000000000000000',
        'session',
        'login',
        {'username': username, 'password': password},
      ],
    };
    final map = await _post(body);
    final error = map['error'];
    if (error is Map) {
      throw UbusException(
        "登录失败：${error['message']?.toString() ?? '用户名或密码错误'}",
      );
    }
    dynamic result;
    try {
      result = _resultOf(map);
    } on UbusException {
      // 密码错误时 ubus 返回非 0 状态码（如 6 = Permission denied）。
      throw UbusException('登录失败：用户名或密码错误');
    }
    String? sid;
    if (result is Map) {
      // OpenWrt / iStoreOS 的 /ubus 返回 "ubus_rpc_session"；
      // 部分 LuCI RPC 风格返回 "sid"。两者都兼容。
      sid = result['ubus_rpc_session']?.toString() ??
          result['sid']?.toString();
    }
    if (sid == null || sid.isEmpty) {
      throw UbusException('登录失败：用户名或密码错误');
    }
    return sid;
  }

  Future<String> _ensureSid() async {
    if (_sid != null) return _sid!;
    final pending = _loginFuture;
    if (pending != null) return pending;
    final future = _login();
    _loginFuture = future;
    try {
      final sid = await future;
      _sid = sid;
      return sid;
    } finally {
      _loginFuture = null;
    }
  }

  /// 调用任意 ubus 方法。失败抛 [UbusException]。
  /// [retry] 仅内部使用：sid 失效时重登并重放一次。
  Future<dynamic> call(
    String object,
    String method, [
    Map<String, dynamic> params = const {},
  ]) async =>
      _call(object, method, params, true);

  Future<dynamic> _call(
    String object,
    String method,
    Map<String, dynamic> params,
    bool retry,
  ) async {
    final sid = await _ensureSid();
    final body = <String, dynamic>{
      'jsonrpc': '2.0',
      'id': _nextId(),
      'method': 'call',
      'params': [sid, object, method, params],
    };
    final map = await _post(body);
    final error = map['error'];
    if (error is Map) {
      final code = error['code'] is int ? error['code'] as int : null;
      // -32002: session 失效；重新登录并重放。
      if (code == -32002 && retry) {
        _sid = null;
        return _call(object, method, params, false);
      }
      throw UbusException(
        error['message']?.toString() ?? 'ubus 调用失败',
        code: code,
      );
    }
    final result = _resultOf(map);
    if (result is List && result.isNotEmpty) return result.first;
    return result;
  }

  /// 读取文件：file read {"path":"/proc/meminfo"} → {"data":"..."}
  Future<String?> readFile(String path) async {
    try {
      final result = await call('file', 'read', {'path': path});
      if (result is Map) return result['data']?.toString();
      return null;
    } on UbusException {
      return null;
    }
  }

  /// 执行 shell 命令（部分固件 ACL 允许）：file exec {"command":"..."}
  Future<String?> exec(String command) async {
    try {
      final result = await call(
        'file',
        'exec',
        {'command': command, 'params': {}},
      );
      if (result is Map) return result['stdout']?.toString();
      return null;
    } on UbusException {
      return null;
    }
  }

  Future<Map<String, dynamic>> _post(Map<String, dynamic> body) async {
    http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$baseUrl/ubus'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw UbusException('连接超时，请检查地址和端口');
    } on Object catch (error) {
      throw UbusException('无法连接：$error');
    }
    if (response.statusCode != 200) {
      throw UbusException('HTTP ${response.statusCode}');
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
    } on Object {
      throw UbusException('返回格式错误（可能不是 LuCI 系统）');
    }
  }

  dynamic _resultOf(Map<String, dynamic> map) {
    final result = map['result'];
    if (result is List && result.length >= 2) {
      final status = result[0];
      if (status is int && status != 0) {
        throw UbusException('ubus 返回错误码 $status');
      }
      return result[1];
    }
    return result;
  }

  int _nextId() => _id++;

  void dispose() => _client.close();
}
