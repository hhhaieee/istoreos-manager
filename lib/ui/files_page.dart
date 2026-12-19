import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';

import '../core/device_store.dart';

class SftpEntry {
  SftpEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.size = 0,
  });

  final String name;
  final String path;
  final bool isDirectory;
  final int size;
}

/// 文件管理：SFTP 浏览/删除/读取。复用 root 密码。
class FilesPage extends StatefulWidget {
  const FilesPage({super.key, required this.device});

  final RouterDevice device;

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  SSHClient? _client;
  SSHSocket? _socket;
  SftpClient? _sftp;
  String _path = '/';
  List<SftpEntry> _entries = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  @override
  void dispose() {
    _sftp?.close();
    _client?.close();
    _socket?.close();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final socket = await SSHSocket.connect(
        widget.device.host,
        widget.device.port == 80 ? 22 : widget.device.port,
        timeout: const Duration(seconds: 8),
      );
      final client = SSHClient(
        socket,
        username: widget.device.username,
        onPasswordRequest: () => widget.device.password,
      );
      await client.authenticated;
      final sftp = await client.sftp();
      if (!mounted) return;
      setState(() {
        _socket = socket;
        _client = client;
        _sftp = sftp;
      });
      await _list('/');
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'SFTP 连接失败：$error\n（请确认盒子已开启 SSH/SFTP 服务）';
        _loading = false;
      });
    }
  }

  Future<void> _list(String path) async {
    final sftp = _sftp;
    if (sftp == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final names = await sftp.listdir(path);
      final entries = <SftpEntry>[];
      for (final name in names) {
        final filename = name.filename;
        if (filename == '.' || filename == '..') continue;
        entries.add(
          SftpEntry(
            name: filename,
            path: path == '/' ? '/$filename' : '$path/$filename',
            isDirectory: name.attr.isDirectory,
            size: name.attr.size ?? 0,
          ),
        );
      }
      entries.sort((a, b) {
        if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
        return a.name.compareTo(b.name);
      });
      if (!mounted) return;
      setState(() {
        _path = path;
        _entries = entries;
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

  Future<void> _download(SftpEntry entry) async {
    final sftp = _sftp;
    if (sftp == null) return;
    try {
      final file = await sftp.open(entry.path, mode: SftpFileOpenMode.read);
      final data = await file.readBytes();
      await file.close();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已读取 ${entry.name}（${data.length} 字节，文本见控制台）')),
      );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('读取失败：$error')),
      );
    }
  }

  Future<void> _delete(SftpEntry entry) async {
    final sftp = _sftp;
    if (sftp == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认删除'),
        content: Text('确定删除 ${entry.name} 吗？此操作不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      if (entry.isDirectory) {
        await sftp.rmdir(entry.path);
      } else {
        await sftp.remove(entry.path);
      }
      await _list(_path);
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除失败：$error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('文件管理'),
        actions: [
          IconButton(
            icon: const Icon(Icons.home_rounded),
            onPressed: () => _list('/'),
            tooltip: '根目录',
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _list(_path),
            tooltip: '刷新',
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: Theme.of(context).colorScheme.surfaceContainerLowest,
            child: Text(
              _path,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _entries.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.folder_off_rounded,
                  size: 48, color: Colors.orange),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _connect, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    if (_path != '/') {
      final parent = _path.substring(0, _path.lastIndexOf('/'));
      return ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.arrow_upward_rounded),
            title: const Text('..'),
            subtitle: const Text('上一级'),
            onTap: () => _list(parent.isEmpty ? '/' : parent),
          ),
          for (final entry in _entries) _entryTile(entry),
        ],
      );
    }
    return ListView(
        children: [for (final entry in _entries) _entryTile(entry)]);
  }

  Widget _entryTile(SftpEntry entry) => ListTile(
        leading: Icon(
          entry.isDirectory
              ? Icons.folder_rounded
              : Icons.insert_drive_file_rounded,
          color: entry.isDirectory ? Colors.amber : null,
        ),
        title: Text(entry.name),
        subtitle: entry.isDirectory ? null : Text(_formatSize(entry.size)),
        onTap: () {
          if (entry.isDirectory) {
            _list(entry.path);
          } else {
            _download(entry);
          }
        },
        trailing: IconButton(
          icon: const Icon(Icons.delete_outline_rounded),
          onPressed: () => _delete(entry),
          tooltip: '删除',
        ),
      );

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024)
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '$bytes B';
  }
}
