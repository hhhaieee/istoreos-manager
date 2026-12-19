import 'dart:async';

import 'package:flutter/material.dart';

import '../core/router_service.dart';
import '../models/system_info.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, required this.service});

  final RouterService service;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  SystemInfo? _info;
  String? _error;
  bool _loading = true;
  Timer? _timer;
  SystemInfo? _previous;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final info = await widget.service.systemInfo();
      if (!mounted) return;
      final prev = _previous;
      double rxRate = 0, txRate = 0;
      if (prev != null) {
        const seconds = 3.0;
        rxRate = (info.netRxBytes - prev.netRxBytes) / seconds;
        txRate = (info.netTxBytes - prev.netTxBytes) / seconds;
        if (rxRate < 0) rxRate = 0;
        if (txRate < 0) txRate = 0;
      }
      final withRate = SystemInfo(
        hostname: info.hostname,
        model: info.model,
        kernel: info.kernel,
        uptimeSeconds: info.uptimeSeconds,
        cpuUsage: info.cpuUsage,
        load: info.load,
        memoryTotal: info.memoryTotal,
        memoryUsed: info.memoryUsed,
        memoryFree: info.memoryFree,
        memoryBuffers: info.memoryBuffers,
        memoryCached: info.memoryCached,
        rootTotal: info.rootTotal,
        rootUsed: info.rootUsed,
        rootFree: info.rootFree,
        tmpTotal: info.tmpTotal,
        tmpUsed: info.tmpUsed,
        tmpFree: info.tmpFree,
        netRxBytes: info.netRxBytes,
        netTxBytes: info.netTxBytes,
        netRxRate: rxRate,
        netTxRate: txRate,
        localTime: info.localTime,
      );
      setState(() {
        _previous = info;
        _info = withRate;
        _error = null;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('系统概览'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _refresh,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _info == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 48),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _refresh, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    final info = _info!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        _boardCard(info),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
                child: _gaugeCard(
              icon: Icons.memory_rounded,
              title: 'CPU',
              value: '${info.cpuUsage}%',
              percent: info.cpuUsage / 100,
              color: _percentColor(info.cpuUsage / 100),
            )),
            const SizedBox(width: 12),
            Expanded(
                child: _gaugeCard(
              icon: Icons.data_usage_rounded,
              title: '内存',
              value: '${(info.memoryUsedReal * 100).toStringAsFixed(0)}%',
              percent: info.memoryUsedReal,
              color: _percentColor(info.memoryUsedReal),
              subtitle: '${_kb(info.memoryUsed)} / ${_kb(info.memoryTotal)}',
            )),
          ],
        ),
        const SizedBox(height: 12),
        _diskCard(
          icon: Icons.sd_card_rounded,
          title: '根分区 /',
          percent: info.rootPercent,
          used: info.rootUsed,
          total: info.rootTotal,
        ),
        const SizedBox(height: 12),
        if (info.tmpTotal > 0) ...[
          _diskCard(
            icon: Icons.temp_preferences_rounded,
            title: '临时分区 /tmp',
            percent: info.tmpPercent,
            used: info.tmpUsed,
            total: info.tmpTotal,
          ),
          const SizedBox(height: 12),
        ],
        _networkCard(info),
        const SizedBox(height: 12),
        _infoCard(info),
      ],
    );
  }

  Widget _boardCard(SystemInfo info) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor:
                      Theme.of(context).colorScheme.primaryContainer,
                  child: const Icon(Icons.router_rounded),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.hostname.isNotEmpty ? info.hostname : 'iStoreOS',
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        info.model.isNotEmpty ? info.model : info.kernel,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                Icon(Icons.schedule_rounded, size: 16, color: Colors.grey),
                const SizedBox(width: 6),
                Text('运行 ${_uptime(info.uptimeSeconds)}'),
                const Spacer(),
                if (info.load.isNotEmpty)
                  Text(
                      '负载 ${info.load.map((e) => e.toStringAsFixed(2)).join(' / ')}'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _gaugeCard({
    required IconData icon,
    required String title,
    required String value,
    required double percent,
    required Color color,
    String? subtitle,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(width: 8),
                Text(title, style: Theme.of(context).textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: Theme.of(context)
                  .textTheme
                  .headlineMedium
                  ?.copyWith(fontWeight: FontWeight.bold, color: color),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: percent.clamp(0, 1),
              backgroundColor: color.withOpacity(0.15),
              color: color,
              borderRadius: BorderRadius.circular(8),
              minHeight: 8,
            ),
          ],
        ),
      ),
    );
  }

  Widget _diskCard({
    required IconData icon,
    required String title,
    required double percent,
    required int used,
    required int total,
  }) {
    final color = _percentColor(percent);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(width: 8),
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                Text(
                  '${(percent * 100).toStringAsFixed(0)}%',
                  style: TextStyle(fontWeight: FontWeight.bold, color: color),
                ),
              ],
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: percent.clamp(0, 1),
              backgroundColor: color.withOpacity(0.15),
              color: color,
              borderRadius: BorderRadius.circular(8),
              minHeight: 8,
            ),
            const SizedBox(height: 8),
            Text(
              '已用 ${_kb(used)} / 共 ${_kb(total)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _networkCard(SystemInfo info) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.network_check_rounded, size: 20),
                const SizedBox(width: 8),
                Text('实时网速', style: Theme.of(context).textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _rate('下载 ↓', info.netRxRate, Colors.green)),
                Expanded(child: _rate('上传 ↑', info.netTxRate, Colors.orange)),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '累计 下载 ${_bytes(info.netRxBytes)} · 上传 ${_bytes(info.netTxBytes)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _rate(String label, double rate, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        Text(
          _speed(rate),
          style: Theme.of(context)
              .textTheme
              .titleLarge
              ?.copyWith(fontWeight: FontWeight.bold, color: color),
        ),
      ],
    );
  }

  Widget _infoCard(SystemInfo info) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.info_outline_rounded, size: 20),
                const SizedBox(width: 8),
                Text('详细信息', style: Theme.of(context).textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 12),
            _row('内核', info.kernel),
            _row('主机名', info.hostname),
            _row('运行时间', _uptime(info.uptimeSeconds)),
            if (info.load.length >= 3)
              _row(
                  '负载', info.load.map((e) => e.toStringAsFixed(2)).join(' / ')),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
                width: 72,
                child: Text(label, style: TextStyle(color: Colors.grey[600]))),
            Expanded(child: Text(value)),
          ],
        ),
      );

  Color _percentColor(double p) {
    if (p < 0.35) return Colors.green;
    if (p < 0.6) return Colors.blue;
    if (p < 0.8) return Colors.orange;
    return Colors.red;
  }

  String _kb(int kb) {
    if (kb >= 1024 * 1024) return '${(kb / 1024 / 1024).toStringAsFixed(1)} GB';
    if (kb >= 1024) return '${(kb / 1024).toStringAsFixed(0)} MB';
    return '$kb KB';
  }

  String _bytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024)
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '$bytes B';
  }

  String _speed(double bytesPerSec) {
    if (bytesPerSec >= 1024 * 1024) {
      return '${(bytesPerSec / 1024 / 1024).toStringAsFixed(2)} MB/s';
    }
    if (bytesPerSec >= 1024) {
      return '${(bytesPerSec / 1024).toStringAsFixed(1)} KB/s';
    }
    return '${bytesPerSec.toStringAsFixed(0)} B/s';
  }

  String _uptime(int seconds) {
    final days = seconds ~/ 86400;
    final hours = (seconds % 86400) ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    if (days > 0) return '$days 天 $hours 小时';
    if (hours > 0) return '$hours 小时 $minutes 分';
    return '$minutes 分钟';
  }
}
