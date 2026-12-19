import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';

import 'device_store.dart';

/// 一次 SSH 命令执行的结果。
class SshResult {
  const SshResult(this.stdout, this.stderr, this.exitCode);

  final String stdout;
  final String stderr;
  final int exitCode;

  bool get ok => exitCode == 0;

  String get combined =>
      [stdout, stderr].where((s) => s.trim().isNotEmpty).join('\n');
}

class SshException implements Exception {
  const SshException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 基于 SSH 的命令执行服务：软件管理 / 进程 / 日志 / Docker / 终端共用一条连接。
///
/// 采用非交互式 execute（不分配 TTY），因此不会出现交互式 shell 的颜色转义
/// 序列（\x1b[0m 之类）被当成命令执行的乱码问题。连接按需建立并复用，断开后
/// 下次调用自动重连。
class SshService {
  SshService(this.device);

  final RouterDevice device;

  SSHClient? _client;
  SSHSocket? _socket;
  Future<void>? _connecting;

  /// 管理端口 80/443 时 SSH 走默认 22；否则沿用登录端口。
  int get sshPort {
    final p = device.port;
    return (p == 80 || p == 443) ? 22 : p;
  }

  Future<SSHClient> _ensure() async {
    final existing = _client;
    if (existing != null) return existing;
    final pending = _connecting;
    if (pending != null) {
      await pending;
      final ready = _client;
      if (ready != null) return ready;
    }
    final future = _connect();
    _connecting = future;
    try {
      await future;
      return _client!;
    } finally {
      _connecting = null;
    }
  }

  Future<void> _connect() async {
    SSHSocket? socket;
    try {
      socket = await SSHSocket.connect(
        device.host,
        sshPort,
        timeout: const Duration(seconds: 10),
      );
      final client = SSHClient(
        socket,
        username: device.username,
        onPasswordRequest: () => device.password,
      );
      await client.authenticated;
      _socket = socket;
      _client = client;
    } on Object catch (error) {
      socket?.close();
      throw SshException('SSH 连接失败：$error');
    }
  }

  /// 执行命令并返回结果。超时或连接断开会抛 [SshException]。
  Future<SshResult> execute(
    String command, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final client = await _ensure();
    try {
      final session = await client.execute(command).timeout(timeout);
      final out = StringBuffer();
      final err = StringBuffer();
      await Future.wait<void>([
        session.stdout.forEach(
          (data) => out.write(utf8.decode(data, allowMalformed: true)),
        ),
        session.stderr.forEach(
          (data) => err.write(utf8.decode(data, allowMalformed: true)),
        ),
      ]).timeout(timeout);
      final code = await session.waitForExit(timeout: timeout) ?? session.exitCode ?? 0;
      return SshResult(out.toString(), err.toString(), code);
    } on SshException {
      rethrow;
    } on Object catch (error) {
      close();
      throw SshException('命令执行失败：$error');
    }
  }

  void close() {
    _client?.close();
    _socket?.close();
    _client = null;
    _socket = null;
  }
}
