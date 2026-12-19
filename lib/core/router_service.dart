import 'dart:async';

import '../models/system_info.dart';
import 'ubus_client.dart';

class _Disk {
  const _Disk(this.total, this.used, this.free);
  final int total;
  final int used;
  final int free;
}

class _Net {
  const _Net(this.rx, this.tx);
  final int rx;
  final int tx;
}

/// 把 ubus 原始数据聚合为 UI 直接可用的模型。
class RouterService {
  RouterService(this.client);

  final UbusClient client;

  int _toInt(Object? value, [int fallback = 0]) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  double _toDouble(Object? value, [double fallback = 0]) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? fallback;
    return fallback;
  }

  /// 系统概览。CPU 通过两次读取 /proc/stat 计算；内存/磁盘读 /proc/meminfo 与 df。
  /// 同时尝试 system board 拿型号。
  Future<SystemInfo> systemInfo() async {
    // 型号：system board
    String model = '';
    String kernel = '';
    String hostname = '';
    try {
      final board = await client.call('system', 'board');
      if (board is Map) {
        model = board['model']?.toString() ?? '';
        kernel = board['kernel']?.toString() ?? '';
        hostname = board['hostname']?.toString() ?? '';
      }
    } on UbusException {
      // ACL 可能不含 system board，忽略。
    }

    // CPU：两次 /proc/stat（间隔 400ms）
    final cpu1 = await _readProcStat();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final cpu2 = await _readProcStat();
    final cpuUsage = _cpuPercent(cpu1, cpu2);

    // 内存
    int memTotal = 0, memFree = 0, memBuffers = 0, memCached = 0, memAvail = 0;
    final meminfo = await client.readFile('/proc/meminfo');
    if (meminfo != null) {
      for (final line in meminfo.split('\n')) {
        final parts = line.split(':');
        if (parts.length != 2) continue;
        final key = parts[0].trim();
        final value = _toInt(parts[1].trim().split(' ').first);
        switch (key) {
          case 'MemTotal':
            memTotal = value;
          case 'MemFree':
            memFree = value;
          case 'Buffers':
            memBuffers = value;
          case 'Cached':
            memCached = value;
          case 'MemAvailable':
            memAvail = value;
        }
      }
    }
    final memUsed =
        memTotal > 0 ? memTotal - (memAvail > 0 ? memAvail : memFree) : 0;

    // 磁盘：df -k / 和 /tmp（优先 file exec，退化到 ubus）
    final root = await _diskUsage('/');
    final tmp = await _diskUsage('/tmp');

    // 负载与运行时间
    final load = await _loadAvg();
    final uptime = await _uptime();

    // 网络累计量
    final net = await _netTotals();

    return SystemInfo(
      hostname: hostname,
      model: model,
      kernel: kernel,
      uptimeSeconds: uptime,
      cpuUsage: cpuUsage,
      load: load,
      memoryTotal: memTotal,
      memoryUsed: memUsed,
      memoryFree: memFree,
      memoryBuffers: memBuffers,
      memoryCached: memCached,
      rootTotal: root.total,
      rootUsed: root.used,
      rootFree: root.free,
      tmpTotal: tmp.total,
      tmpUsed: tmp.used,
      tmpFree: tmp.free,
      netRxBytes: net.rx,
      netTxBytes: net.tx,
    );
  }

  Future<List<int>> _readProcStat() async {
    final text = await client.readFile('/proc/stat');
    if (text == null) return List.filled(8, 0);
    final line = text.split('\n').firstWhere(
          (l) => l.startsWith('cpu '),
          orElse: () => 'cpu 0 0 0 0 0 0 0 0',
        );
    final parts = line.split(RegExp(r'\s+'));
    return [
      for (var i = 1; i <= 7 && i < parts.length; i++) _toInt(parts[i]),
    ];
  }

  int _cpuPercent(List<int> a, List<int> b) {
    if (a.length < 4 || b.length < 4) return 0;
    int totalA = 0, totalB = 0;
    for (final v in a) {
      totalA += v;
    }
    for (final v in b) {
      totalB += v;
    }
    final idleA = a.length > 3 ? a[3] + (a.length > 4 ? a[4] : 0) : 0;
    final idleB = b.length > 3 ? b[3] + (b.length > 4 ? b[4] : 0) : 0;
    final totalDelta = totalB - totalA;
    final idleDelta = idleB - idleA;
    if (totalDelta <= 0) return 0;
    final used = totalDelta - idleDelta;
    return (used * 100 / totalDelta).clamp(0, 100).round();
  }

  Future<_Disk> _diskUsage(String path) async {
    final out = await client.exec('df -k $path | tail -n 1');
    if (out != null) {
      final parts = out.trim().split(RegExp(r'\s+'));
      if (parts.length >= 4) {
        return _Disk(
          _toInt(parts[1]),
          _toInt(parts[2]),
          _toInt(parts[3]),
        );
      }
    }
    return const _Disk(0, 0, 0);
  }

  Future<List<double>> _loadAvg() async {
    final text = await client.readFile('/proc/loadavg');
    if (text == null) return [];
    final parts = text.trim().split(RegExp(r'\s+'));
    return [
      for (var i = 0; i < 3 && i < parts.length; i++) _toDouble(parts[i]),
    ];
  }

  Future<int> _uptime() async {
    final text = await client.readFile('/proc/uptime');
    if (text == null) return 0;
    return _toDouble(text.trim().split(' ').first).round();
  }

  Future<_Net> _netTotals() async {
    final text = await client.readFile('/proc/net/dev');
    if (text == null) return const _Net(0, 0);
    int rx = 0, tx = 0;
    for (final line in text.split('\n').skip(2)) {
      final parts = line.split(':');
      if (parts.length != 2) continue;
      final fields = parts[1].trim().split(RegExp(r'\s+'));
      if (fields.length < 9) continue;
      rx += _toInt(fields[0]);
      tx += _toInt(fields[8]);
    }
    return _Net(rx, tx);
  }

  /// 网络接口列表：network.interface dump
  Future<List<InterfaceInfo>> interfaces() async {
    try {
      final result = await client.call('network.interface', 'dump');
      final list = (result is Map ? result['interface'] : null) as List? ?? [];
      return [
        for (final item in list)
          if (item is Map)
            InterfaceInfo(
              name: item['interface']?.toString() ?? '',
              up: item['up'] == true,
              ipv4: _firstIpv4(item['ipv4-address']),
              mac: item['data']?['macaddr']?.toString() ?? '',
              rxBytes: _toInt(item['statistics']?['rx_bytes']),
              txBytes: _toInt(item['statistics']?['tx_bytes']),
            ),
      ];
    } on UbusException {
      return [];
    }
  }

  String _firstIpv4(Object? addresses) {
    if (addresses is! List) return '';
    for (final a in addresses) {
      if (a is Map && a['address'] != null) return a['address'].toString();
    }
    return '';
  }

  /// DHCP 客户端：luci-rpc getDHCPLeases
  Future<List<DhcpLease>> dhcpLeases() async {
    try {
      final result = await client.call('luci-rpc', 'getDHCPLeases');
      if (result is! List) return [];
      return [
        for (final item in result)
          if (item is Map)
            DhcpLease(
              hostname:
                  item['hostname']?.toString() ?? item['ip']?.toString() ?? '?',
              ip: item['ip']?.toString() ?? '',
              mac: item['mac']?.toString() ?? '',
            ),
      ];
    } on UbusException {
      return [];
    }
  }

  /// 进程列表：优先 luci getProcessList，退化到 ps。
  Future<List<ProcessInfo>> processes() async {
    final out = await client.exec('ps | head -n 30');
    if (out == null) return [];
    final result = <ProcessInfo>[];
    for (final line in out.split('\n').skip(1)) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length < 5) continue;
      result.add(
        ProcessInfo(
          pid: _toInt(parts[0]),
          name: parts.last,
          cpu: _toDouble(parts[2]),
          memory: _toDouble(parts[3]),
        ),
      );
    }
    return result;
  }

  /// 系统日志：logread 尾部。
  Future<String> logs({int lines = 200}) async {
    final out = await client.exec('logread | tail -n $lines');
    return out ?? '';
  }

  /// Docker 容器：docker ps -a。未安装时返回空。
  Future<List<DockerContainer>> dockerContainers() async {
    final out = await client.exec(
      'docker ps -a --format "{{.ID}}|{{.Names}}|{{.Image}}|{{.Status}}" 2>/dev/null',
    );
    if (out == null || out.trim().isEmpty) return [];
    return [
      for (final line in out.split('\n'))
        if (line.trim().isNotEmpty) _parseDockerLine(line),
    ];
  }

  DockerContainer _parseDockerLine(String line) {
    final parts = line.split('|');
    final status = parts.length > 3 ? parts[3] : '';
    return DockerContainer(
      id: parts.isNotEmpty ? parts[0] : '',
      name: parts.length > 1 ? parts[1] : '',
      image: parts.length > 2 ? parts[2] : '',
      status: status,
      running: status.toLowerCase().contains('up'),
    );
  }

  Future<bool> reboot() async {
    try {
      await client.call('system', 'reboot');
      return true;
    } on UbusException {
      return (await client.exec('reboot')) != null;
    }
  }

  Future<bool> restartNetwork() async {
    return (await client.exec('/etc/init.d/network restart')) != null;
  }
}
