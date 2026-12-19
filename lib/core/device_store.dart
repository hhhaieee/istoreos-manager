import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class RouterDevice {
  RouterDevice({
    required this.name,
    required this.host,
    required this.username,
    required this.password,
    this.port = 80,
    this.secure = false,
  });

  final String name;
  final String host;
  final String username;
  final String password;
  final int port;
  final bool secure;

  Map<String, dynamic> toJson() => {
        'name': name,
        'host': host,
        'username': username,
        'password': password,
        'port': port,
        'secure': secure,
      };

  factory RouterDevice.fromJson(Map<String, dynamic> json) => RouterDevice(
        name: json['name']?.toString() ?? '',
        host: json['host']?.toString() ?? '',
        username: json['username']?.toString() ?? 'root',
        password: json['password']?.toString() ?? '',
        port: json['port'] is int ? json['port'] as int : 80,
        secure: json['secure'] == true,
      );
}

class DeviceStore {
  static const _key = 'router_devices';
  static const _activeKey = 'active_device';

  /// 安全获取 SharedPreferences：TrollStore 等无沙盒环境可能抛异常，
  /// 任何异常都返回 null，避免启动流程卡死。
  Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } on Object {
      return null;
    }
  }

  Future<List<RouterDevice>> devices() async {
    try {
      final prefs = await _prefs();
      if (prefs == null) return [];
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List;
      return [
        for (final item in list)
          RouterDevice.fromJson(item as Map<String, dynamic>)
      ];
    } on Object {
      return [];
    }
  }

  Future<void> saveDevices(List<RouterDevice> devices) async {
    try {
      final prefs = await _prefs();
      if (prefs == null) return;
      await prefs.setString(
        _key,
        jsonEncode([for (final d in devices) d.toJson()]),
      );
    } on Object {
      // 存储失败不影响连接流程
    }
  }

  Future<void> upsert(RouterDevice device) async {
    final list = await devices();
    final index = list.indexWhere(
      (d) => d.host == device.host && d.username == device.username,
    );
    if (index >= 0) {
      list[index] = device;
    } else {
      list.add(device);
    }
    await saveDevices(list);
    await setActive(device);
  }

  Future<RouterDevice?> active() async {
    try {
      final prefs = await _prefs();
      if (prefs == null) return null;
      final raw = prefs.getString(_activeKey);
      if (raw == null || raw.isEmpty) return null;
      return RouterDevice.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  Future<void> setActive(RouterDevice device) async {
    try {
      final prefs = await _prefs();
      if (prefs == null) return;
      await prefs.setString(_activeKey, jsonEncode(device.toJson()));
    } on Object {
      // 存储失败不影响连接流程
    }
  }

  /// 退出登录：清除已保存的设备列表与当前设备（账号密码、地址全部删除）。
  Future<void> clearAll() async {
    try {
      final prefs = await _prefs();
      if (prefs == null) return;
      await prefs.remove(_key);
      await prefs.remove(_activeKey);
    } on Object {
      // 存储失败不影响退出流程
    }
  }
}
