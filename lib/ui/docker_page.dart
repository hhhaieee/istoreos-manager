import 'package:flutter/material.dart';

import '../core/router_service.dart';
import '../models/system_info.dart';

class DockerPage extends StatefulWidget {
  const DockerPage({super.key, required this.service});

  final RouterService service;

  @override
  State<DockerPage> createState() => _DockerPageState();
}

class _DockerPageState extends State<DockerPage> {
  List<DockerContainer> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.service.dockerContainers();
      if (!mounted) return;
      setState(() {
        _items = items;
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

  Future<void> _toggle(DockerContainer c) async {
    final action = c.running ? 'stop' : 'start';
    await widget.service.client.exec('docker $action ${c.id}');
    await Future<void>.delayed(const Duration(seconds: 1));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('容器管理'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _load,
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(child: Text(_error!));
    }
    if (_items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.inventory_2_outlined,
                  size: 56, color: Colors.grey),
              const SizedBox(height: 12),
              const Text(
                '未检测到 Docker 容器',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 8),
              Text(
                '可能未安装 Docker，或当前 ACL 不允许执行命令。',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey[600], fontSize: 13),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _load, child: const Text('刷新')),
            ],
          ),
        ),
      );
    }
    final running = _items.where((c) => c.running).length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Icon(Icons.inventory_2_rounded,
                    size: 32, color: Colors.blue),
                const SizedBox(width: 12),
                Text(
                  '共 ${_items.length} 个容器 · $running 个运行中',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final c in _items)
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: c.running
                    ? Colors.green.withOpacity(0.15)
                    : Colors.grey.withOpacity(0.15),
                child: Icon(
                  c.running ? Icons.play_arrow_rounded : Icons.stop_rounded,
                  color: c.running ? Colors.green : Colors.grey,
                ),
              ),
              title: Text(c.name,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  Text('镜像：${c.image}'),
                  const SizedBox(height: 2),
                  Text(
                    c.status,
                    style: TextStyle(
                      color: c.running ? Colors.green : Colors.grey[600],
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              isThreeLine: true,
              trailing: FilledButton.tonal(
                onPressed: () => _toggle(c),
                child: Text(c.running ? '停止' : '启动'),
              ),
            ),
          ),
      ],
    );
  }
}
