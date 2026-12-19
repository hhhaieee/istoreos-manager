import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ssh_service.dart';

/// SSH 终端：采用非交互式命令执行器，避免交互式 shell 的 ANSI 颜色转义
/// 序列被当成命令回显造成的乱码（满屏 "-ash: xxx: not found"）。
class TerminalPage extends StatefulWidget {
  const TerminalPage({
    super.key,
    required this.ssh,
    required this.host,
    this.onExit,
  });

  final SshService ssh;
  final String host;
  final VoidCallback? onExit;

  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage> {
  final _output = ValueNotifier<String>('');
  final _command = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _busy = false;
  String? _error;
  final List<String> _history = <String>[];
  int _historyIndex = 0;

  static const _prompt = '# ';

  @override
  void initState() {
    super.initState();
    _append('已连接到 ${widget.host}\r\n');
    _append('输入命令后点执行（或回车）。支持上下键切换历史命令。\r\n\r\n');
  }

  @override
  void dispose() {
    _output.dispose();
    _command.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 去掉 ANSI 转义序列，避免颜色控制码显示为方块乱码。
  String _clean(String text) {
    return text.replaceAll(
      RegExp(
        r'\x1B(?:[@-Z\\-_]|\[[0-?]*[ -/]*[@-~]|\][^\x07\x1B]*(?:\x07|\x1B\\))',
      ),
      '',
    );
  }

  void _append(String text) {
    final next = _output.value + _clean(text);
    _output.value =
        next.length > 30000 ? next.substring(next.length - 30000) : next;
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

  Future<void> _send() async {
    if (_busy) return;
    final cmd = _command.text.trim();
    if (cmd.isEmpty) return;
    _history.add(cmd);
    _historyIndex = _history.length;
    _command.clear();
    _append('$_prompt$cmd\r\n');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.ssh.execute(cmd);
      if (result.stdout.isNotEmpty) _append(result.stdout);
      if (result.stderr.isNotEmpty) _append(result.stderr);
      _append('\r\n');
    } on Object catch (error) {
      setState(() => _error = error.toString());
      _append('错误：$error\r\n\r\n');
    } finally {
      if (mounted) setState(() => _busy = false);
      _focus.requestFocus();
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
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
      _command.selection = TextSelection.fromPosition(
        TextPosition(offset: _command.text.length),
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: '返回概览',
          onPressed: () {
            _focus.unfocus();
            widget.onExit?.call();
          },
        ),
        title: const Text('SSH 终端'),
        actions: [
          IconButton(
            icon: const Icon(Icons.content_copy_rounded),
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: _output.value)),
            tooltip: '复制全部输出',
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_rounded),
            onPressed: () => _output.value = '',
            tooltip: '清空输出',
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => _focus.requestFocus(),
              child: Container(
                color: Colors.black,
                padding: const EdgeInsets.all(12),
                child: ValueListenableBuilder<String>(
                  valueListenable: _output,
                  builder: (context, text, child) => SingleChildScrollView(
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
          if (_error != null)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.errorContainer,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                _error!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                  fontSize: 12,
                ),
              ),
            ),
          Container(
            color: Theme.of(context).colorScheme.surfaceContainerLowest,
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              children: [
                Text(_prompt, style: const TextStyle(fontFamily: 'monospace')),
                Expanded(
                  child: Focus(
                    onKeyEvent: _handleKey,
                    child: TextField(
                      controller: _command,
                      focusNode: _focus,
                      textInputAction: TextInputAction.go,
                      autocorrect: false,
                      enableSuggestions: false,
                      enabled: !_busy,
                      style: const TextStyle(fontFamily: 'monospace'),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                ),
                IconButton(
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                  onPressed: _busy ? null : _send,
                  tooltip: '执行',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
