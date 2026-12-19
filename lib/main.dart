import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/device_store.dart';
import 'core/router_service.dart';
import 'core/ssh_service.dart';
import 'core/ubus_client.dart';
import 'ui/login_page.dart';
import 'ui/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RouterManagerApp());
}

class RouterManagerApp extends StatelessWidget {
  const RouterManagerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'iStore 管家',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1E6FD9),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      home: const _Bootstrap(),
    );
  }
}

/// 冷启动：若有已保存设备则自动连，否则进登录页。
class _Bootstrap extends StatefulWidget {
  const _Bootstrap();

  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  late final Future<RouterDevice?> _activeFuture;

  @override
  void initState() {
    super.initState();
    // 给启动读取加超时兜底：任何情况下都不能卡在白屏转圈。
    _activeFuture = DeviceStore()
        .active()
        .timeout(const Duration(seconds: 3), onTimeout: () => null)
        .catchError((_) => null);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<RouterDevice?>(
      future: _activeFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done ||
            snapshot.hasError) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final device = snapshot.data;
        if (device == null) {
          return LoginPage(onConnected: _openHome);
        }
        return LoginPage(
          initial: device,
          autoConnect: true,
          onConnected: _openHome,
        );
      },
    );
  }

  void _openHome(UbusClient client, RouterDevice device) {
    final ssh = SshService(device);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => HomePage(
          service: RouterService(client, ssh: ssh),
          client: client,
          ssh: ssh,
          device: device,
          onLogout: () => _logout(client, ssh),
        ),
      ),
    );
  }

  /// 退出登录：清除账号密码、断开连接，回到干净的登录页（不自动连接）。
  Future<void> _logout(UbusClient client, SshService ssh) async {
    await DeviceStore().clearAll();
    ssh.close();
    client.dispose();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => LoginPage(onConnected: _openHome),
      ),
    );
  }
}
