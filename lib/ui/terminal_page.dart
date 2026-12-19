import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/device_store.dart';

/// SSH 终端：复用登录时的 root/密码走 SSH（需盒子开启 SSH 服务，默认端口 22）。
class TerminalPage extends StatefulWidget {
  const TerminalPage({super.key, required this.device});

  final RouterDevice device;

  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage> {
  final _output = ValueNotifier<String>('');
  final _command = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  SSHClient? _client;
  SSHSocket? _socket;
  SSHShell? _shell;
  bool _connecting = false;
  String? _error;
  final List<String> _history = [];
  int _historyIndex = -1;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  @override
  void dispose() {
    _shell?.close();
    _client?.close();
    _socket?.close();
    _output.dispose();
    _command.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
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
      await client.authenticate();
      final shell = await client.shell();
      if (!mounted) return;
      setState(() {
        _socket = socket;
        _client = client;
        _shell = shell;
        _connecting = false;
      });
      shell.stdout.listen(_onData);
      shell.stderr.listen(_onData);
      _append('\r\n已连接到 ${widget.device.host}\r\n');
      _focus.requestFocus();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error = 'SSH 连接失败：$error\n（请确认盒子已开启 SSH 服务）';
      });
    }
  }

  void _onData(List<int> data) {
    _append(String.fromCharCodes(data));
  }

  void _append(String text) {
    final next = _output.value + text;
    // 限制输出长度，避免长日志卡 UI。
    _output.value =
        next.length > 20000 ? next.substring(next.length - 20000) : next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _send() {
    final shell = _shell;
    if (shell == null) return;
    final cmd = _command.text;
    if (cmd.trim().isEmpty) return;
    _history.add(cmd);
    _historyIndex = _history.length;
    _append('$cmd\n');
    shell.write(utf8.encode('$cmd\n'));
    _command.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('SSH 终端'),
        actions: [
          if (_shell != null)
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _connect,
              tooltip: '重新连接',
            ),
          IconButton(
            icon: const Icon(Icons.content_copy_rounded),
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: _output.value)),
            tooltip: '复制全部输出',
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_connecting) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded,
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
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: () => _focus.requestFocus(),
            child: Container(
              color: Colors.black,
              padding: const EdgeInsets.all(12),
              child: ValueListenableBuilder<String>(
                valueListenable: _output,
                builder: (_, text, _) => SingleChildScrollView(
                  controller: _scroll,
                  child: SelectableText(
                    text.isEmpty ? ' ' : text,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      color: Color(0xFFE0E0E0),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Container(
          color: Theme.of(context).colorScheme.surfaceContainerLowest,
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(
            children: [
              const Text('\$ ', style: TextStyle(fontFamily: 'monospace')),
              Expanded(
                child: TextField(
                  controller: _command,
                  focusNode: _focus,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.go,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                  ),
                  onSubmitted: (_) => _send(),
                  onKeyEvent: (node, event) {
                    // 上下键翻历史命令。
                    if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                        _history.isNotEmpty &&
                        _historyIndex > 0) {
                      _historyIndex--;
                      _command.text = _history[_historyIndex];
                      _command.selection = TextSelection.fromPosition(
                        TextPosition(offset: _command.text.length),
                      );
                      return KeyEventResult.handled;
                    }
                    if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
                        _historyIndex < _history.length - 1) {
                      _historyIndex++;
                      _command.text = _history[_historyIndex];
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                ),
              ),
              IconButton(
                icon: const Icon(Icons.send_rounded),
                onPressed: _send,
                tooltip: '执行',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
