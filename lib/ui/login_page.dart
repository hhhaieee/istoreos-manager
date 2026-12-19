import 'package:flutter/material.dart';

import '../core/device_store.dart';
import '../core/ubus_client.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    this.initial,
    this.autoConnect = false,
    required this.onConnected,
  });

  final RouterDevice? initial;
  final bool autoConnect;
  final void Function(UbusClient client, RouterDevice device) onConnected;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _host = TextEditingController();
  final _port = TextEditingController(text: '80');
  final _user = TextEditingController(text: 'root');
  final _pass = TextEditingController();
  bool _secure = false;
  bool _obscure = true;
  bool _connecting = false;
  String? _error;
  late final DeviceStore _store = DeviceStore();
  bool _autoTried = false;

  @override
  void initState() {
    super.initState();
    final device = widget.initial;
    if (device != null) {
      _name.text = device.name;
      _host.text = device.host;
      _port.text = device.port.toString();
      _user.text = device.username;
      _pass.text = device.password;
      _secure = device.secure;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _port.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.autoConnect && !_autoTried) {
      _autoTried = true;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _connect(save: false));
    }
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.router_rounded,
                      size: 72,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'iStore 管家',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '管理你的 iStoreOS / OpenWrt 路由器与盒子',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 32),
                    TextFormField(
                      controller: _host,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: '管理地址',
                        hintText: '如 192.168.1.1 或 192.168.1.1:8080',
                        prefixIcon: Icon(Icons.dns_rounded),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? '请输入管理地址' : null,
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _port,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: '端口',
                              prefixIcon: Icon(Icons.numbers_rounded),
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              final n = int.tryParse(v ?? '');
                              if (n == null || n < 1 || n > 65535) {
                                return '端口无效';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _user,
                            decoration: const InputDecoration(
                              labelText: '用户名',
                              prefixIcon: Icon(Icons.person_rounded),
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? '请输入用户名'
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _pass,
                      obscureText: _obscure,
                      decoration: InputDecoration(
                        labelText: '密码（网页管理密码）',
                        prefixIcon: const Icon(Icons.lock_rounded),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_rounded
                                : Icons.visibility_off_rounded,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) =>
                          (v == null || v.isEmpty) ? '请输入密码' : null,
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      title: const Text('使用 HTTPS'),
                      subtitle: const Text('若管理页面是 https 则开启'),
                      value: _secure,
                      onChanged: (v) => setState(() => _secure = v),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: theme.colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed:
                          _connecting ? null : () => _connect(save: true),
                      icon: _connecting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.link_rounded),
                      label: Text(_connecting ? '连接中…' : '连接'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '原理：通过 LuCI 内置的 /ubus 接口登录，无需在路由器安装任何脚本。',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _connect({required bool save}) async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _connecting = true;
      _error = null;
    });

    // 允许 "host:port" 写法覆盖端口输入框。
    var host = _host.text.trim();
    var port = int.tryParse(_port.text.trim()) ?? 80;
    final maybePort = host.split(':');
    if (maybePort.length == 2) {
      final p = int.tryParse(maybePort[1]);
      if (p != null) {
        host = maybePort[0];
        port = p;
      }
    }

    final device = RouterDevice(
      name: _name.text.trim().isEmpty ? host : _name.text.trim(),
      host: host,
      username: _user.text.trim(),
      password: _pass.text,
      port: port,
      secure: _secure,
    );
    final client = UbusClient(
      host: device.host,
      username: device.username,
      password: device.password,
      port: device.port,
      secure: device.secure,
    );
    try {
      await client.connect();
      if (save) await _store.upsert(device);
      if (!mounted) return;
      setState(() => _connecting = false);
      widget.onConnected(client, device);
    } on Object catch (error) {
      client.dispose();
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error = error.toString();
      });
    }
  }
}
