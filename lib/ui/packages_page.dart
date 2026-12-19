import 'package:flutter/material.dart';

import '../core/router_service.dart';
import '../models/system_info.dart';

/// 已知应用服务的友好名称与图标映射。
class _KnownApp {
  const _KnownApp(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

const Map<String, _KnownApp> _kKnownApps = {
  'openclash': _KnownApp('OpenClash', Icons.vpn_key_rounded, Colors.indigo),
  'clash': _KnownApp('Clash', Icons.vpn_key_rounded, Colors.indigo),
  'passwall': _KnownApp('PassWall', Icons.travel_explore_rounded, Colors.teal),
  'shadowsocksr': _KnownApp(
      'ShadowSocksR', Icons.lock_rounded, Colors.deepPurple),
  'ssr': _KnownApp('ShadowSocksR', Icons.lock_rounded, Colors.deepPurple),
  'adguardhome': _KnownApp(
      'AdGuard Home', Icons.shield_rounded, Colors.orange),
  'adblock': _KnownApp('AdBlock', Icons.block_rounded, Colors.red),
  'dockerd': _KnownApp('Docker', Icons.inventory_2_rounded, Colors.blue),
  'dockerman': _KnownApp('Docker 管理', Icons.inventory_2_rounded, Colors.blue),
  'ttyd': _KnownApp('ttyd 终端', Icons.terminal_rounded, Colors.grey),
  'filebrowser': _KnownApp(
      '文件浏览器', Icons.folder_rounded, Colors.lightBlue),
  'transmission': _KnownApp(
      'Transmission', Icons.download_rounded, Colors.green),
  'qbittorrent': _KnownApp(
      'qBittorrent', Icons.download_rounded, Colors.green),
  'mosquitto': _KnownApp('MQTT', Icons.wifi_rounded, Colors.cyan),
  'nginx': _KnownApp('Nginx', Icons.web_rounded, Colors.green),
  'samba4': _KnownApp('Samba', Icons.folder_shared_rounded, Colors.amber),
  'vsftpd': _KnownApp('FTP', Icons.cloud_upload_rounded, Colors.amber),
  'zerotier': _KnownApp('ZeroTier', Icons.hub_rounded, Colors.blueGrey),
  'wireguard': _KnownApp('WireGuard', Icons.vpn_lock_rounded, Colors.blueGrey),
  'tailscale': _KnownApp('Tailscale', Icons.hub_rounded, Colors.blueGrey),
  'homeassistant': _KnownApp(
      'Home Assistant', Icons.home_rounded, Colors.lightGreen),
  'emby': _KnownApp('Emby', Icons.movie_rounded, Colors.deepOrange),
  'jellyfin': _KnownApp('Jellyfin', Icons.movie_rounded, Colors.purple),
};

class PackagesPage extends StatefulWidget {
  const PackagesPage({super.key, required this.service});

  final RouterService service;

  @override
  State<PackagesPage> createState() => _PackagesPageState();
}

class _PackagesPageState extends State<PackagesPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _search = TextEditingController();

  List<String> _services = [];
  final Map<String, bool> _status = {};
  final Map<String, bool> _enabled = {};
  List<InstalledPackage> _packages = [];
  bool _loading = true;
  String? _error;
  String? _busyService;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final services = await widget.service.serviceScripts();
      final packagesFuture = widget.service.installedPackages();
      final statusFuture = widget.service.servicesStatus(services);
      final enabledFuture = Future.wait(
        services.map((s) => widget.service.serviceEnabled(s)),
      );
      final packages = await packagesFuture;
      final statuses = await statusFuture;
      final enabledList = await enabledFuture;
      if (!mounted) return;
      final enabled = <String, bool>{};
      for (var i = 0; i < services.length; i++) {
        enabled[services[i]] = i < enabledList.length && enabledList[i];
      }
      setState(() {
        _services = services;
        _status.clear();
        _status.addAll(statuses);
        _enabled.clear();
        _enabled.addAll(enabled);
        _packages = packages;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  _KnownApp? _known(String name) => _kKnownApps[name.toLowerCase()];

  List<String> get _filteredServices {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return _services;
    return _services.where((s) {
      if (s.toLowerCase().contains(q)) return true;
      final known = _known(s);
      return known != null && known.label.toLowerCase().contains(q);
    }).toList();
  }

  List<InstalledPackage> get _filteredPackages {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return _packages;
    return _packages
        .where((p) => p.name.toLowerCase().contains(q))
        .toList();
  }

  Future<void> _action(String name, String action) async {
    setState(() => _busyService = name);
    final ok = await widget.service.serviceAction(name, action);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? '$name 已执行 $action' : '$name 执行 $action 失败',
        ),
      ),
    );
    setState(() => _busyService = null);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await _load();
  }

  Future<void> _toggleEnable(String name) async {
    final target = !(_enabled[name] ?? false);
    final ok = await widget.service.serviceEnable(name, target);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? '$name 已${target ? '设为自启' : '取消自启'}' : '操作失败，请重试',
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('软件管理'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: '服务', icon: Icon(Icons.apps_rounded)),
            Tab(text: '软件包', icon: Icon(Icons.inventory_2_outlined)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _load,
            tooltip: '刷新',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _errorView()
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: '搜索服务或软件包…',
                          prefixIcon: const Icon(Icons.search_rounded),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          isDense: true,
                        ),
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabs,
                        children: [
                          _servicesView(),
                          _packagesView(),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _errorView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded,
                  size: 48, color: Colors.orange),
              const SizedBox(height: 12),
              Text('加载失败：$_error', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );

  Widget _servicesView() {
    final items = _filteredServices;
    if (items.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            '未获取到服务列表\n请确认 SSH 已开启且账号密码正确',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final running = items.where((s) => _status[s] == true).length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.apps_rounded, size: 28, color: Colors.blue),
                const SizedBox(width: 12),
                Text(
                  '共 ${items.length} 个服务 · $running 个运行中',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final name in items) _serviceCard(name),
      ],
    );
  }

  Widget _serviceCard(String name) {
    final known = _known(name);
    final isRunning = _status[name] ?? false;
    final isEnabled = _enabled[name] ?? false;
    final busy = _busyService == name;
    final color = known?.color ?? Colors.blueGrey;
    final icon = known?.icon ?? Icons.extension_rounded;
    final label = known?.label ?? name;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: color.withOpacity(0.14),
                  child: Icon(icon, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isRunning ? Colors.green : Colors.grey,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isRunning ? '运行中' : '已停止',
                            style: TextStyle(
                              color: isRunning ? Colors.green : Colors.grey,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            isEnabled ? '开机自启' : '手动启动',
                            style: TextStyle(
                              color: isEnabled ? Colors.blue : Colors.grey,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                    isEnabled
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    color: isEnabled ? Colors.blue : null,
                  ),
                  tooltip: isEnabled ? '取消自启' : '设为自启',
                  onPressed: () => _toggleEnable(name),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: busy ? null : () => _action(name, 'start'),
                    child: const Text('启动'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy ? null : () => _action(name, 'stop'),
                    child: const Text('停止'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy ? null : () => _action(name, 'restart'),
                    child: const Text('重启'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _packagesView() {
    final items = _filteredPackages;
    if (items.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            '未获取到软件包列表\n请确认 SSH 可用（opkg list-installed）',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final p = items[i];
        final known = _known(p.name);
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: (known?.color ?? Colors.blueGrey).withOpacity(0.14),
            child: Icon(
              known?.icon ?? Icons.inventory_2_outlined,
              color: known?.color ?? Colors.blueGrey,
              size: 20,
            ),
          ),
          title: Text(known?.label ?? p.name),
          subtitle: Text(
            p.version.isNotEmpty ? '版本 ${p.version}' : p.name,
            style: const TextStyle(fontSize: 12),
          ),
        );
      },
    );
  }
}
