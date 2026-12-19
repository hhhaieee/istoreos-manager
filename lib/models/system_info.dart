/// 系统概览：一次刷新聚合 CPU / 内存 / 磁盘 / 负载 / 网络速率。
class SystemInfo {
  SystemInfo({
    this.hostname = '',
    this.model = '',
    this.kernel = '',
    this.uptimeSeconds = 0,
    this.cpuUsage = 0,
    this.load = const [],
    this.memoryTotal = 0,
    this.memoryUsed = 0,
    this.memoryFree = 0,
    this.memoryBuffers = 0,
    this.memoryCached = 0,
    this.rootTotal = 0,
    this.rootUsed = 0,
    this.rootFree = 0,
    this.tmpTotal = 0,
    this.tmpUsed = 0,
    this.tmpFree = 0,
    this.netRxBytes = 0,
    this.netTxBytes = 0,
    this.netRxRate = 0,
    this.netTxRate = 0,
    this.localTime = '',
  });

  final String hostname;
  final String model;
  final String kernel;
  final int uptimeSeconds;
  final int cpuUsage; // 0..100
  final List<double> load; // 1/5/15 分钟负载
  final int memoryTotal; // KB
  final int memoryUsed;
  final int memoryFree;
  final int memoryBuffers;
  final int memoryCached;
  final int rootTotal; // KB
  final int rootUsed;
  final int rootFree;
  final int tmpTotal;
  final int tmpUsed;
  final int tmpFree;
  final int netRxBytes; // 累计字节
  final int netTxBytes;
  final double netRxRate; // 字节/秒
  final double netTxRate;
  final String localTime;

  double get memoryPercent => memoryTotal > 0 ? memoryUsed / memoryTotal : 0;
  double get rootPercent => rootTotal > 0 ? rootUsed / rootTotal : 0;
  double get tmpPercent => tmpTotal > 0 ? tmpUsed / tmpTotal : 0;

  /// 实际内存占用率（扣除 buffers/cached），更贴近真实使用。
  double get memoryUsedReal {
    if (memoryTotal <= 0) return 0;
    final real = memoryUsed - memoryBuffers - memoryCached;
    return (real < 0 ? 0 : real) / memoryTotal;
  }
}

class InterfaceInfo {
  InterfaceInfo({
    required this.name,
    this.up = false,
    this.ipv4 = '',
    this.mac = '',
    this.rxBytes = 0,
    this.txBytes = 0,
  });

  final String name;
  final bool up;
  final String ipv4;
  final String mac;
  final int rxBytes;
  final int txBytes;
}

class DhcpLease {
  DhcpLease({
    required this.hostname,
    required this.ip,
    required this.mac,
  });

  final String hostname;
  final String ip;
  final String mac;
}

class ProcessInfo {
  ProcessInfo({
    required this.pid,
    required this.name,
    this.cpu = 0,
    this.memory = 0,
  });

  final int pid;
  final String name;
  final double cpu;
  final double memory;
}

class DockerContainer {
  DockerContainer({
    required this.id,
    required this.name,
    required this.image,
    required this.status,
    this.running = false,
  });

  final String id;
  final String name;
  final String image;
  final String status;
  final bool running;
}

/// LuCI「服务」菜单里的一个应用服务，对应一个可打开的管理页面。
class AppService {
  AppService({
    required this.id,
    required this.title,
    required this.luciPath,
    this.running = false,
  });

  /// 服务标识，如 openclash、ddns。
  final String id;

  /// 显示名称。
  final String title;

  /// LuCI 菜单路径，如 admin/services/openclash。
  final String luciPath;

  /// 是否运行中（可选，批量查询）。
  final bool running;
}

/// 已安装的软件包（opkg list-installed）。
class InstalledPackage {
  InstalledPackage({
    required this.name,
    this.version = '',
    this.running = false,
    this.enabled = false,
  });

  final String name;
  final String version;
  final bool running;
  final bool enabled;
}
