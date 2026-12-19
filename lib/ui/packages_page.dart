import 'package:flutter/material.dart';

import '../core/ubus_client.dart';
import '../core/router_service.dart';
import '../models/system_info.dart';
import 'luci_web_page.dart';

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
  const PackagesPage({
    super.key,
    required this.service,
    required this.client,
  });

  final RouterService service;
  final UbusClient client;

  @override
  State<PackagesPage> createState() => _PackagesPageState();
}

class _PackagesPageState extends State<PackagesPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _search = TextEditingController();

  List<AppService> _apps = [];
  List<InstalledPackage> _packages = [];
  bool _loading = true;
  String? _error;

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
      // 只列已安装的应用服务；批量查状态，避免逐服务往返导致转圈。
      final appsFuture = widget.service.appServices();
      final packagesFuture = widget.service.installedPackages();
      final results = await Future.wait<List<dynamic>>([
        appsFuture,
        packagesFuture,
      ]);
      if (!mounted) return;
      setState(() {
        _apps = results[0].cast<AppService>();
        _packages = results[1].cast<InstalledPackage>();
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

  List<AppService> get _filteredServices {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return _apps;
    return _apps.where((s) {
      if (s.id.toLowerCase().contains(q)) return true;
      if (s.title.toLowerCase().contains(q)) return true;
      final known = _known(s.id);
      return known != null && known.label.toLowerCase().contains(q);
    }).toList();
  }

  /// 点服务卡片：内嵌打开对应的 LuCI 管理页面。
  void _openService(AppService app) {
    final known = _known(app.id);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LuciWebPage(
          baseUrl: widget.client.baseUrl,
          luciPath: app.luciPath,
          title: known?.label ?? app.title,
          sessionId: widget.client.sessionId,
        ),
      ),
    );
  }

  List<InstalledPackage> get _filteredPackages {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return _packages;
    return _packages
        .where((p) => p.name.toLowerCase().contains(q))
        .toList();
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
            '未获取到应用服务\n请确认 LuCI 服务菜单或 SSH 可用',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final running = items.where((s) => s.running).length;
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
                Expanded(
                  child: Text(
                    '共 ${items.length} 个应用 · $running 个运行中',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Text(
            '点按进入服务管理设置页',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
        ),
        for (final app in items) _serviceCard(app),
      ],
    );
  }

  Widget _serviceCard(AppService app) {
    final known = _known(app.id);
    final isRunning = app.running;
    final color = known?.color ?? Colors.blueGrey;
    final icon = known?.icon ?? Icons.extension_rounded;
    final label = known?.label ?? app.title;

    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withOpacity(0.14),
          child: Icon(icon, color: color),
        ),
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Row(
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
          ],
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _openService(app),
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
