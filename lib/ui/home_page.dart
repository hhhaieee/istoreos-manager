import 'package:flutter/material.dart';

import '../core/device_store.dart';
import '../core/router_service.dart';
import '../core/ssh_service.dart';
import '../core/ubus_client.dart';
import 'dashboard_page.dart';
import 'tools_page.dart';
import 'terminal_page.dart';
import 'files_page.dart';
import 'packages_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.service,
    required this.client,
    required this.ssh,
    required this.device,
    required this.onLogout,
  });

  final RouterService service;
  final UbusClient client;
  final SshService ssh;
  final RouterDevice device;
  final Future<void> Function() onLogout;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    _pages = [
      DashboardPage(service: widget.service),
      ToolsPage(service: widget.service, onLogout: widget.onLogout),
      TerminalPage(
        ssh: widget.ssh,
        host: widget.device.host,
        username: widget.device.username,
        onExit: () => setState(() => _tab = 0),
      ),
      FilesPage(device: widget.device),
      PackagesPage(service: widget.service, client: widget.client),
    ];
  }

  @override
  Widget build(BuildContext context) {
    const labels = ['概览', '工具', '终端', '文件', '软件'];
    const outlines = [
      Icons.space_dashboard_outlined,
      Icons.build_outlined,
      Icons.terminal_outlined,
      Icons.folder_outlined,
      Icons.apps_outlined,
    ];
    const filleds = [
      Icons.space_dashboard_rounded,
      Icons.build_rounded,
      Icons.terminal_rounded,
      Icons.folder_rounded,
      Icons.apps_rounded,
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          for (var i = 0; i < labels.length; i++)
            NavigationDestination(
              icon: Icon(outlines[i]),
              selectedIcon: Icon(filleds[i]),
              label: labels[i],
            ),
        ],
      ),
    );
  }
}
