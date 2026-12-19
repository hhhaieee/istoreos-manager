import 'dart:async';

import 'package:flutter/material.dart';

import '../core/router_service.dart';
import '../models/system_info.dart';

class ToolsPage extends StatefulWidget {
  const ToolsPage({
    super.key,
    required this.service,
    required this.onLogout,
  });

  final RouterService service;
  final Future<void> Function() onLogout;

  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('工具箱')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section('快捷操作'),
          _actionTile(
            icon: Icons.power_settings_new_rounded,
            color: Colors.red,
            title: '重启系统',
            subtitle: '重启后连接会断开，请稍候重新连接',
            onTap: () => _confirm(
              title: '确认重启',
              message: '确定要重启路由器吗？重启期间网络会中断。',
              action: () => widget.service.reboot(),
              success: '重启指令已发送',
            ),
          ),
          _actionTile(
            icon: Icons.restart_alt_rounded,
            color: Colors.orange,
            title: '重启网络',
            subtitle: '重启网络服务，不断开系统',
            onTap: () => _confirm(
              title: '确认重启网络',
              message: '确定要重启网络服务吗？',
              action: () => widget.service.restartNetwork(),
              success: '网络重启指令已发送',
            ),
          ),
          const SizedBox(height: 12),
          _section('信息与状态'),
          _actionTile(
            icon: Icons.dns_rounded,
            color: Colors.blue,
            title: '已连接设备',
            subtitle: 'DHCP 租约与局域网客户端',
            onTap: () => _push(const _LeasesPage()),
          ),
          _actionTile(
            icon: Icons.memory_rounded,
            color: Colors.purple,
            title: '进程列表',
            subtitle: '查看当前运行的进程',
            onTap: () => _push(const _ProcessesPage()),
          ),
          _actionTile(
            icon: Icons.article_rounded,
            color: Colors.teal,
            title: '系统日志',
            subtitle: 'logread 最近日志',
            onTap: () => _push(const _LogsPage()),
          ),
          const SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: Colors.red.withOpacity(0.12),
                child: const Icon(Icons.logout_rounded, color: Colors.red),
              ),
              title: const Text(
                '退出登录',
                style: TextStyle(color: Colors.red),
              ),
              subtitle: const Text('清除本机保存的账号密码并断开连接'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _confirmLogout,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认退出'),
        content: const Text(
          '将清除本机保存的账号和密码并断开连接，下次打开需要重新登录。确定退出吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await widget.onLogout();
  }

  void _push(Widget page) {
    // 注入 service：三个子页都从 InheritedWidget 取，避免构造传参歧义。
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ServiceProvider(
          service: widget.service,
          child: page,
        ),
      ),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
        ),
      );

  Widget _actionTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) =>
      Card(
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: color.withOpacity(0.12),
            child: Icon(icon, color: color),
          ),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        ),
      );

  Future<void> _confirm({
    required String title,
    required String message,
    required Future<bool> Function() action,
    required String success,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final result = await action();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result ? success : '操作失败，请重试')),
    );
  }
}

/// 把 RouterService 传给子详情页。
class _ServiceProvider extends InheritedWidget {
  const _ServiceProvider({required this.service, required super.child});
  final RouterService service;

  static RouterService of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ServiceProvider>()!.service;

  @override
  bool updateShouldNotify(_ServiceProvider oldWidget) => false;
}

abstract class _ServicePageState<T extends StatefulWidget> extends State<T> {
  RouterService get service => _ServiceProvider.of(context);
}

class _LeasesPage extends StatefulWidget {
  const _LeasesPage();

  @override
  State<_LeasesPage> createState() => _LeasesPageState();
}

class _LeasesPageState extends _ServicePageState<_LeasesPage> {
  List<DhcpLease> _items = [];
  bool _loading = true;
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy) return;
    _busy = true;
    try {
      final items = await service.dhcpLeases();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('已连接设备'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _load,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: _items.isEmpty
                    ? ListView(
                        children: const [
                          SizedBox(height: 120),
                          Center(child: Text('未获取到设备（请检查 SSH 连接）')),
                        ],
                      )
                    : ListView.builder(
                        itemCount: _items.length,
                        itemBuilder: (context, i) {
                          final item = _items[i];
                          return ListTile(
                            leading: const Icon(Icons.devices_rounded),
                            title: Text(item.hostname),
                            subtitle: Text('${item.ip} · ${item.mac}'),
                          );
                        },
                      ),
              ),
      );
}

class _ProcessesPage extends StatefulWidget {
  const _ProcessesPage();

  @override
  State<_ProcessesPage> createState() => _ProcessesPageState();
}

class _ProcessesPageState extends _ServicePageState<_ProcessesPage> {
  List<ProcessInfo> _items = [];
  bool _loading = true;
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy) return;
    _busy = true;
    try {
      final items = await service.processes();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('进程列表'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _load,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: _items.isEmpty
                    ? ListView(
                        children: const [
                          SizedBox(height: 120),
                          Center(child: Text('未获取到进程（请检查 SSH 连接）')),
                        ],
                      )
                    : ListView.builder(
                        itemCount: _items.length,
                        itemBuilder: (context, i) {
                          final item = _items[i];
                          return ListTile(
                            leading: CircleAvatar(child: Text('${item.pid}')),
                            title: Text(item.name),
                            subtitle:
                                Text('CPU ${item.cpu}% · MEM ${item.memory}%'),
                          );
                        },
                      ),
              ),
      );
}

class _LogsPage extends StatefulWidget {
  const _LogsPage();

  @override
  State<_LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends _ServicePageState<_LogsPage> {
  String _logs = '';
  bool _loading = true;
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy) return;
    _busy = true;
    try {
      final logs = await service.logs();
      if (!mounted) return;
      setState(() {
        _logs = logs;
        _loading = false;
      });
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('系统日志'),
          actions: [
            IconButton(
                icon: const Icon(Icons.refresh_rounded), onPressed: _load),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: _logs.isEmpty
                    ? ListView(
                        children: const [
                          SizedBox(height: 120),
                          Center(child: Text('未获取到日志（请检查 SSH 连接）')),
                        ],
                      )
                    : ListView(
                        children: [
                          SelectableText(
                            _logs,
                            style: const TextStyle(
                                fontFamily: 'monospace', fontSize: 12),
                          ),
                        ],
                      ),
              ),
      );
}
