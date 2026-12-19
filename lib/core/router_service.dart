import 'dart:async';
import 'dart:convert';

import '../models/system_info.dart';
import 'ssh_service.dart';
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

/// 把 ubus / SSH 原始数据聚合为 UI 直接可用的模型。
///
/// 命令执行优先走 SSH（root 直连，ACL 不限制），失败才退回 ubus file exec。
/// 这样进程、日志、Docker、软件管理等在 ubus ACL 受限的固件上也能工作。
class RouterService {
  RouterService(this.client, {this.ssh});

  final UbusClient client;
  final SshService? ssh;

  /// 统一命令执行：优先 SSH，失败/不可用时退回 ubus。
  Future<String?> exec(String command) async {
    final s = ssh;
    if (s != null) {
      try {
        final result = await s.execute(command);
        return result.stdout;
      } on Object {
        // SSH 执行失败，退回 ubus。
      }
    }
    try {
      return await client.exec(command);
    } on Object {
      return null;
    }
  }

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

  /// 读取文件内容：SSH cat 优先（root 直连，绕过 ubus ACL），失败退回 ubus file read。
  /// 用于读取 /proc 等虚拟文件——这些在 iStoreOS 默认 ubus ACL 下通常读不到。
  Future<String?> _cat(String path) async {
    final out = await exec('cat $path 2>/dev/null');
    if (out != null && out.trim().isNotEmpty) return out;
    return client.readFile(path);
  }

  /// 系统概览。所有原始数据统一走 SSH cat（绕开 ubus ACL），失败退回 ubus。
  Future<SystemInfo> systemInfo() async {
    // 型号 / 内核 / 主机名：优先 SSH 直接读系统文件，失败退回 system board。
    String model = '';
    String kernel = '';
    String hostname = '';
    final modelOut = await _cat('/tmp/sysinfo/model');
    if (modelOut != null && modelOut.trim().isNotEmpty) {
      model = modelOut.trim();
    }
    final kernelOut = await _cat('/proc/version');
    if (kernelOut != null && kernelOut.trim().isNotEmpty) {
      // "Linux version 5.10.x ..." 取到 "5.10.x"
      final m = RegExp(r'version\s+(\S+)').firstMatch(kernelOut);
      if (m != null) {
        kernel = m.group(1) ?? '';
      } else {
        // 按 /proc/version 格式：Linux version X ...
        final parts = kernelOut.trim().split(RegExp(r'\s+'));
        if (parts.length >= 3) kernel = parts[2];
      }
    }
    final hostOut = await _cat('/proc/sys/kernel/hostname');
    if (hostOut != null && hostOut.trim().isNotEmpty) {
      hostname = hostOut.trim();
    }
    // 若 SSH 读取有缺，退回 ubus system board 补齐。
    if (model.isEmpty || kernel.isEmpty || hostname.isEmpty) {
      try {
        final board = await client.call('system', 'board');
        if (board is Map) {
          if (model.isEmpty) model = board['model']?.toString() ?? '';
          if (kernel.isEmpty) kernel = board['kernel']?.toString() ?? '';
          if (hostname.isEmpty) hostname = board['hostname']?.toString() ?? '';
        }
      } on UbusException {
        // ACL 可能不含 system board，忽略。
      }
    }

    // CPU：两次 /proc/stat（间隔 400ms）
    final cpu1 = await _readProcStat();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final cpu2 = await _readProcStat();
    final cpuUsage = _cpuPercent(cpu1, cpu2);

    // 内存
    int memTotal = 0, memFree = 0, memBuffers = 0, memCached = 0, memAvail = 0;
    final meminfo = await _cat('/proc/meminfo');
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
    final text = await _cat('/proc/stat');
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
    final out = await exec('df -k $path | tail -n 1');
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
    final text = await _cat('/proc/loadavg');
    if (text == null) return [];
    final parts = text.trim().split(RegExp(r'\s+'));
    return [
      for (var i = 0; i < 3 && i < parts.length; i++) _toDouble(parts[i]),
    ];
  }

  Future<int> _uptime() async {
    final text = await _cat('/proc/uptime');
    if (text == null) return 0;
    return _toDouble(text.trim().split(' ').first).round();
  }

  Future<_Net> _netTotals() async {
    final text = await _cat('/proc/net/dev');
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

  /// 已连接设备：优先 SSH 读 /tmp/dhcp.leases（绕开 luci-rpc ACL 限制），
  /// 失败退回 luci-rpc getDHCPLeases。
  Future<List<DhcpLease>> dhcpLeases() async {
    final out = await exec('cat /tmp/dhcp.leases 2>/dev/null');
    if (out != null && out.trim().isNotEmpty) {
      final result = <DhcpLease>[];
      for (final line in out.split('\n')) {
        final parts = line.trim().split(RegExp(r'\s+'));
        // 格式：时间戳 MAC IP 主机名 client-id
        if (parts.length < 4) continue;
        var hostname = parts[3];
        if (hostname == '*' || hostname.isEmpty) hostname = parts[2];
        result.add(DhcpLease(
          hostname: hostname,
          ip: parts[2],
          mac: parts[1],
        ));
      }
      if (result.isNotEmpty) return result;
    }
    // 兜底：luci-rpc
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
    final out = await exec('ps -w | head -n 40');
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
    final out = await exec('logread 2>/dev/null | tail -n $lines');
    return out ?? '';
  }

  /// Docker 容器：docker ps -a。未安装时返回空。
  Future<List<DockerContainer>> dockerContainers() async {
    final out = await exec(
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
    // 优先 SSH（ACL 不限制），失败退回 ubus。
    final s = ssh;
    if (s != null) {
      try {
        await s.execute('reboot');
        return true;
      } on Object {
        // 继续尝试 ubus。
      }
    }
    try {
      await client.call('system', 'reboot');
      return true;
    } on UbusException {
      return (await exec('reboot')) != null;
    }
  }

  Future<bool> restartNetwork() async {
    return (await exec('/etc/init.d/network restart')) != null;
  }

  // ============ 软件 / 服务管理（走 SSH）============

  /// 列出已安装软件包（opkg list-installed）。返回 "名称 版本" 行。
  Future<List<InstalledPackage>> installedPackages() async {
    final out = await exec('opkg list-installed 2>/dev/null');
    if (out == null || out.trim().isEmpty) return [];
    final result = <InstalledPackage>[];
    for (final line in out.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final parts = trimmed.split(RegExp(r'\s+'));
      if (parts.isEmpty) continue;
      result.add(InstalledPackage(
        name: parts[0],
        version: parts.length > 1 ? parts[1] : '',
      ));
    }
    return result;
  }

  /// 列出 /etc/init.d 下的服务脚本（可启动/停止的服务）。
  Future<List<String>> serviceScripts() async {
    final out = await exec(
      "ls -1 /etc/init.d/ 2>/dev/null | grep -v -E '^(README|functions|rc\\.local|done|boot)'",
    );
    if (out == null || out.trim().isEmpty) return [];
    return out
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// 查询服务运行状态：/etc/init.d/<name> status 或 pgrep 兜底。
  Future<bool> serviceStatus(String name) async {
    final out = await exec('/etc/init.d/$name status 2>&1');
    if (out != null && out.trim().isNotEmpty) {
      final lower = out.toLowerCase();
      if (lower.contains('not running') ||
          lower.contains('stopped') ||
          lower.contains('inactive') ||
          lower.contains('not enabled')) {
        return false;
      }
      if (lower.contains('running') ||
          lower.contains('active') ||
          lower.contains('started')) {
        return true;
      }
    }
    // 兜底：用 pgrep 匹配进程名。
    final pgrep = await exec("pgrep -f '$name' >/dev/null 2>&1 && echo yes || echo no");
    return pgrep != null && pgrep.trim().contains('yes');
  }

  /// 批量查询服务状态，返回 name -> 是否运行。
  Future<Map<String, bool>> servicesStatus(List<String> names) async {
    final result = <String, bool>{};
    for (final name in names) {
      result[name] = await serviceStatus(name);
    }
    return result;
  }

  /// 对服务执行 start/stop/restart。
  Future<bool> serviceAction(String name, String action) async {
    final out = await exec('/etc/init.d/$name $action 2>&1');
    return out != null;
  }

  /// 查询服务是否开机自启（enabled）。
  Future<bool> serviceEnabled(String name) async {
    final out = await exec('/etc/init.d/$name enabled 2>&1');
    if (out == null) return false;
    final lower = out.toLowerCase();
    return lower.contains('enabled') && !lower.contains('not enabled');
  }

  /// 设置服务开机自启 / 禁用。
  Future<bool> serviceEnable(String name, bool enable) async {
    final action = enable ? 'enable' : 'disable';
    return (await exec('/etc/init.d/$name $action 2>&1')) != null;
  }

  /// 判断某软件包是否已安装。
  Future<bool> isPackageInstalled(String name) async {
    final out = await exec("opkg list-installed '$name' 2>/dev/null");
    return out != null && out.trim().isNotEmpty;
  }

  /// 纯系统内置 / 非应用类服务，不出现在「软件」列表里。
  /// 这些是 LuCI 菜单的顶层分类或 OpenWrt 基础服务，不是用户安装的应用。
  static const Set<String> _systemServiceIds = {
    'terminal', 'ttyd', 'terminal',
    'network', 'firewall', 'system', 'services', 'status', 'admin',
    'uci', 'leds', 'wireless', 'timeserver', 'ntp', 'sysntpd',
  };

  /// 读取 LuCI「服务」菜单里已安装的应用服务。
  ///
  /// iStoreOS / OpenWrt 的 LuCI 菜单定义在 /usr/share/luci/menu.d/*.json，
  /// 形如 "admin/services/openclash": { "title": "OpenClash", ... }。
  /// 这里读出这些配置，取一级服务项，并排除系统内置项。
  /// 老版本 LuCI 没有 menu.d 时，退回扫描 /etc/init.d 并用 opkg 交叉过滤。
  Future<List<AppService>> appServices() async {
    final items = <String, AppService>{};

    // 主路径：解析 LuCI menu.d JSON。
    final jsonOut = await exec(
      'cat /usr/share/luci/menu.d/*.json 2>/dev/null',
    );
    if (jsonOut != null && jsonOut.trim().isNotEmpty) {
      final merged = _mergeJsonObjects(jsonOut);
      for (final entry in merged.entries) {
        final key = entry.key;
        final parts = key.split('/');
        // 只取 admin/services/<id> 这一级（3 段），排除子菜单。
        if (parts.length != 3 || parts[0] != 'admin' || parts[1] != 'services') {
          continue;
        }
        final id = parts[2];
        if (id.isEmpty || _systemServiceIds.contains(id.toLowerCase())) {
          continue;
        }
        String title = id;
        final value = entry.value;
        if (value is Map) {
          final t = value['title']?.toString();
          if (t != null && t.isNotEmpty) title = t;
        }
        items.putIfAbsent(
          id,
          () => AppService(id: id, title: title, luciPath: key),
        );
      }
    }

    // 兜底：读不到 menu.d 时，扫描 /etc/init.d 并用 opkg 已安装列表过滤。
    if (items.isEmpty) {
      final scripts = await serviceScripts();
      final installed = await installedPackages();
      final installedNames = {
        for (final p in installed) p.name.toLowerCase(),
      };
      for (final s in scripts) {
        final lower = s.toLowerCase();
        if (_systemServiceIds.contains(lower)) continue;
        if (!installedNames.contains(lower)) continue;
        items.putIfAbsent(
          s,
          () => AppService(
            id: s,
            title: s,
            luciPath: 'admin/services/$s',
          ),
        );
      }
    }

    // 批量查询运行状态（一条命令，避免逐服务往返导致转圈）。
    if (items.isNotEmpty) {
      final statusMap = await _batchServiceStatus(items.keys.toList());
      final withStatus = <String, AppService>{};
      for (final entry in items.entries) {
        withStatus[entry.key] = AppService(
          id: entry.value.id,
          title: entry.value.title,
          luciPath: entry.value.luciPath,
          running: statusMap[entry.key] ?? false,
        );
      }
      return withStatus.values.toList()
        ..sort((a, b) => a.title.compareTo(b.title));
    }
    return items.values.toList();
  }

  /// 把多个 JSON 对象（cat 拼接）解析成一张合并的 key->value 表。
  Map<String, dynamic> _mergeJsonObjects(String text) {
    final merged = <String, dynamic>{};
    final decoder = const JsonDecoder();
    var buffer = StringBuffer();
    var depth = 0;
    var inString = false;
    var escape = false;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      buffer.write(ch);
      if (inString) {
        if (escape) {
          escape = false;
        } else if (ch == r'\') {
          escape = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) {
          final chunk = buffer.toString().trim();
          if (chunk.isNotEmpty) {
            try {
              final obj = decoder.convert(chunk);
              if (obj is Map) merged.addAll(obj.cast<String, dynamic>());
            } on Object {
              // 单个文件解析失败不影响其它。
            }
          }
          buffer.clear();
        }
      }
    }
    return merged;
  }

  /// 批量查询服务运行状态：一条 shell 命令返回 name|0/1 多行。
  Future<Map<String, bool>> _batchServiceStatus(List<String> names) async {
    final result = <String, bool>{};
    if (names.isEmpty) return result;
    final cmds = names.map((n) {
      // 用 init.d status 或 pgrep 兜底，输出 name|1/0。
      return "_s='$n'; "
          "if /etc/init.d/\$_s status >/dev/null 2>&1; then echo \"\$_s|1\"; "
          "elif pgrep -f \$_s >/dev/null 2>&1; then echo \"\$_s|1\"; "
          "else echo \"\$_s|0\"; fi";
    }).join('; ');
    final out = await exec(cmds);
    if (out == null) return result;
    for (final line in out.split('\n')) {
      final parts = line.trim().split('|');
      if (parts.length == 2) {
        result[parts[0]] = parts[1] == '1';
      }
    }
    return result;
  }
}
